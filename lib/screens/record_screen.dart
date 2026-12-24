import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../platform.dart';
import '../projects.dart';
import 'meeting_type_picker.dart';
import '../services/channel_split.dart';
import '../services/live_stt.dart';
import '../services/local_speech.dart';
import '../services/rolling.dart';
import '../services/speech_gate.dart';
import '../services/mic_watch.dart';
import '../services/pipeline.dart';
import '../services/notify.dart';
import '../services/project_memory.dart';
import '../services/recorder.dart';
import '../services/record_habits.dart';
import '../services/storage_guard.dart';
import '../services/system_audio.dart';
import '../services/wav_writer.dart';
import '../settings.dart';
import '../storage.dart';
import 'battery_guide.dart';
import 'call_guide.dart';
import 'language_packs_screen.dart';
import 'settings_screen.dart';
import 'meeting_lang_picker.dart';
import 'ready_tips.dart';
import 'recording_host.dart';
import 'widgets.dart';

/// Records a meeting. Pops with the new meeting id once stopped.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, this.setup});

  /// Choices made before recording (null: everything from Settings).
  final RecordSetup? setup;

  /// Id of the meeting being recorded right now, if any.
  static String? activeId;

  /// Makes the live connections in tests, in place of [liveConnectionFor].
  @visibleForTesting
  static LiveConnection Function(
    String provider,
    String key, {
    String language,
    List<String> terms,
  })?
  connectForTest;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final _rec = MeetingRecorder();
  Meeting? _meeting;
  bool _paused = false;
  bool _stopping = false;
  String? _error;
  bool _micDenied = false;
  var _silence = SilenceWatch();

  /// Notices a recording that hears nothing, e.g. the microphone alone
  /// while an online meeting plays in headphones.
  var _quiet = QuietWatch();

  /// Whether this device can record its own sound (online meetings).
  bool _systemOk = false;

  /// Where the recording was loud enough to hold speech, so lines a
  /// recogniser makes up from silence can be dropped afterwards.
  var _speech = SpeechMap();
  int _levelReadings = 0;
  Timer? _micPoll;
  MicStatus _micHint = noMicStatus;
  bool _alerting = false;
  final _watch = Stopwatch();
  Timer? _ticker;
  StreamSubscription? _ampSub;
  LiveTranscriber? _live;

  /// Why this recording has no live transcript (null: it has one).
  LiveOff? _liveOff;

  /// On device was chosen, but an online service transcribes live because
  /// the meeting language has no pack on the phone.
  bool _liveStandIn = false;
  RollingNotes? _notes;
  WavWriter? _wav;
  SoundSource _source = SoundSource.mic;

  /// The sources chosen for this recording. [_source] is what is recorded
  /// now: the microphone alone while the device sound of both is missing.
  SoundSource _wanted = SoundSource.mic;

  /// Set while the device sound asked for is not recorded, saying why:
  /// it never started (device_sound_off) or ended by itself
  /// (device_sound_lost).
  String? _deviceOff;

  /// Android's question, or the start of the capture, is not answered yet.
  bool _deviceAsking = false;

  /// Goes up when a recording ends, so a late answer is not taken for the
  /// next one.
  int _round = 0;
  final _mixer = PcmMixer();

  /// Mic and device sound together: turns down the microphone's echo of
  /// the loudspeakers, and keeps how loud each side was.
  var _echo = EchoGate();
  ChannelLevels? _levelsOut;
  StreamSubscription<Uint8List>? _sysSub;
  Timer? _clock;
  bool _liveWasConnected = true;
  final _scroll = ScrollController();
  final List<double> _levels = List.filled(48, 0, growable: true);

  /// Minutes of recording the free storage still holds (null: unknown).
  int? _minutesLeft;
  double _bytesPerSec = 32000;
  Timer? _storageTimer;
  bool _storageWarned = false;

  /// When the microphone was last opened again after it went quiet.
  DateTime _lastRestart = DateTime.fromMillisecondsSinceEpoch(0);

  /// Time since the microphone last sent sound.
  final _micSeen = Stopwatch();
  bool _restarting = false;

  /// Choices for this recording; kept here so starting over (e.g. with
  /// both sound sources) keeps what was picked.
  late final RecordSetup? _setup = widget.setup;

  /// Spoken language now; can be switched while recording.
  late String _lang = _setup?.meetingLang ?? Settings.instance.meetingLang;

  /// Microphone mode chosen for this recording: on the setup sheet, else
  /// in Settings.
  String get _micSetting => _setup?.micMode ?? Settings.instance.micMode;

  @override
  void initState() {
    super.initState();
    RecordingHost.instance.onStop = _stop;
    _start();
  }

  Future<void> _start() async {
    if (!await _rec.ensurePermissions()) {
      if (mounted) {
        setState(() {
          _error = t('mic_denied_settings');
          _micDenied = true;
        });
      }
      return;
    }
    if (mounted) await maybeShowBatteryGuide(context);
    // With the "record during calls" helper on, record through the input
    // Android keeps open during a phone or Zalo/Zoom/Meet... call.
    MeetingRecorder.callHelper = await MicPlatform.callHelperEnabled();
    final s = Settings.instance;
    final store = MeetingStore.instance;
    final now = DateTime.now();
    final setup = _setup;
    // On device needs the pack of this meeting's language; without it an
    // online service with a key stands in, else the meeting is
    // transcribed after recording and the screen says why.
    final live = chooseLive(
      chosen: s.liveStt,
      packReady:
          (s.liveStt == 'local' || s.liveOverLimit) &&
          await LocalPacks.instance.readyFor(_lang),
      cloud: s.cloudLive,
      overLimit: s.liveOverLimit,
    );
    final liveProvider = live.provider;
    _liveOff = live.off;
    _liveStandIn =
        s.liveStt == 'local' && liveProvider != null && liveProvider != 'local';
    _systemOk = await SystemAudio.instance.supported();
    var source = SoundSource.parse(setup?.source ?? startSource(_systemOk));
    if (source.usesSystem && !_systemOk) {
      source = SoundSource.mic;
    }
    _source = _wanted = source;
    _deviceOff = null;
    // Live transcription and device sound both need the raw sound, which
    // is written to a WAV file as it comes.
    final raw = liveProvider != null || source.usesSystem;
    final ext = raw ? 'wav' : await _rec.fileExtension();
    _bytesPerSec = recordingBytesPerSecond(ext, high: s.audioQuality == 'high');
    final free = await MicPlatform.freeBytes();
    if (free != null) {
      _minutesLeft = minutesLeft(free, _bytesPerSec);
      if (_minutesLeft! < minStartMinutes) {
        if (mounted) {
          setState(
            () =>
                _error = t('storage_full_start')
                    .replaceAll('{min}', '$_minutesLeft'),
          );
        }
        return;
      }
    }
    final typed = setup?.title.trim() ?? '';
    final m = Meeting(
      id: store.newId(),
      title: typed.isNotEmpty ? typed : '# ${t('meetings')} ${fmtDate(now)}',
      createdAt: now,
      audioFile: 'audio.$ext',
      status: MeetingStatus.recording,
      liveStt: liveProvider,
      livePending: liveProvider != null,
      meetingType: setup?.meetingType,
      // Kept on the meeting, so a later change in Settings leaves it alone.
      meetingLang: _lang,
      outputLang: setup?.outputLang,
      soundSource: source.name,
      prep: setup?.prep,
      consentAt: setup?.consentAt,
      attendees: [
        ...?setup?.prep?.attendees,
        for (final n in setup?.expected ?? const <String>[]) Attendee(name: n),
      ],
    );
    // Saved before recording starts, so an interrupted meeting can be recovered.
    await store.save(m);
    // Filed into the project picked before recording, or else the one
    // shown on the home screen.
    final project = setup != null
        ? setup.projectId
        : ProjectStore.instance.current;
    if (project != null) await ProjectStore.instance.assign([m.id], project);
    RecordScreen.activeId = m.id;
    try {
      if (raw) {
        await _startRaw(m, liveProvider);
      } else {
        await _rec
            .start(
              await store.audioPath(m),
              config: MeetingRecorder.configFor(
                extension: ext,
                // Without live sound the microphone cannot be switched
                // mid-way, so auto takes the mode that also hears voices
                // far from the phone.
                micMode: _micSetting == 'auto' ? 'far' : _micSetting,
                quality: s.audioQuality,
                bluetooth: s.useBluetoothMic,
              ),
              title: t('recording'),
              text: t('notif_text'),
            )
            .timeout(const Duration(seconds: 15));
      }
    } catch (e) {
      // Never show a "recording" screen that is not recording.
      debugPrint('recording failed to start: $e');
      RecordScreen.activeId = null;
      _live?.cancel();
      _clock?.cancel();
      await _sysSub?.cancel();
      await SystemAudio.instance.stop();
      await _pcmSub?.cancel();
      await _wav?.close().catchError((_) {});
      await _levelsOut?.close();
      await _rec.cancel().catchError((_) {});
      await store.delete(m.id);
      if (mounted) {
        setState(
          () => _error = e is _SystemAudioDenied
              ? t('system_audio_denied')
              : '${t(source.usesSystem ? 'system_audio_failed' : 'record_failed')}\n$e',
        );
      }
      return;
    }
    _meeting = m;
    _watch.start();
    var ticks = 0;
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      setState(() {});
      RecordingHost.instance.seconds.value = _watch.elapsed.inSeconds;
      // Keep the saved duration current every 30 s for recovery.
      if (++ticks % 60 == 0) {
        m.durationSec = _watch.elapsed.inSeconds;
        final live = _live;
        if (live != null) {
          m.segments = List.of(live.lines);
          m.liveGaps = List.of(live.gaps);
        }
        if (_notes case final n?) m.liveChunks = List.of(n.chunks);
        // A full storage is handled by the storage check; a failed save
        // must not stop the recording.
        store.save(m).catchError((Object e) => debugPrint('save failed: $e'));
      }
    });
    _storageTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkStorage(),
    );
    // Android's own view of the microphone: a call, or this recording
    // being silenced because another app took the microphone.
    _micPoll = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!_paused) _micHint = await MicPlatform.status();
      if (_micHint.callHelper) MeetingRecorder.callHelper = true;
      _watchMicStream();
      _watchQuietVoices();
      await _watchDeviceSound();
    });
    if (!raw) {
      _ampSub = _rec.amplitude().listen((a) => _onLevel(a.current));
    }
    setState(() {});
  }

  StreamSubscription<Uint8List>? _pcmSub;
  DateTime _lastLevel = DateTime.fromMillisecondsSinceEpoch(0);
  double _peakDb = -160;

  /// Records raw sound to a WAV file, from the microphone, the device's
  /// own sound or both mixed, and streams it to live transcription if on.
  Future<void> _startRaw(Meeting m, String? provider) async {
    final s = Settings.instance;
    final wav = WavWriter(await MeetingStore.instance.audioPath(m));
    await wav.open();
    wav.onError = (e) {
      debugPrint('recording write failed: $e');
      _stopForStorage();
    };
    _wav = wav;
    if (_source == SoundSource.both) {
      final levels = ChannelLevels(
        '${(await MeetingStore.instance.dirFor(m.id)).path}/$channelLevelsFile',
      );
      try {
        await levels.open();
        _levelsOut = levels;
      } catch (e) {
        // Only the labels "me" / "the others" are lost without it.
        debugPrint('channel levels not kept: $e');
      }
    }
    LiveTranscriber? live;
    if (provider != null) {
      final memory = await memoryFor(m);
      live = LiveTranscriber(
        provider,
        () => (RecordScreen.connectForTest ?? liveConnectionFor)(
          provider,
          provider == 'local' ? '' : s.key(Settings.keyFor(provider))!,
          // Read at each new session, so a switch takes effect.
          language: _lang,
          terms: hearingTerms(s, m, memory),
        ),
      );
      live.addListener(_onLive);
      _live = live;
      _notes = RollingNotes.forLive(
        live,
        s,
        outputLang: reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang),
      );
    }
    final title = t('recording');
    final text = t(provider != null ? 'live_notif_text' : 'notif_text');

    void emit(
      Uint8List pcm,
      double? micDb, {
      Uint8List? micPart,
      Uint8List? sysPart,
    }) {
      wav.add(pcm);
      _levelsOut?.add(micPart, sysPart, pcm.length);
      live?.add(pcm);
      // The recorder reports no level for raw sound: measure it here,
      // five times a second like the file recorder does.
      final db = pcmDb(pcm);
      if (db > _peakDb) _peakDb = db;
      if (micDb != null && micDb > _peakMicDb) _peakMicDb = micDb;
      final sysDb = _source.usesSystem ? _mixer.systemDb : null;
      if (sysDb != null && sysDb > _peakSysDb) _peakSysDb = sysDb;
      final now = DateTime.now();
      if (now.difference(_lastLevel).inMilliseconds >= 200) {
        _lastLevel = now;
        _onLevel(
          _peakDb,
          micDb: micDb == null ? null : _peakMicDb,
          systemDb: sysDb == null ? null : _peakSysDb,
        );
        _peakDb = -160;
        _peakMicDb = -160;
        _peakSysDb = -160;
      }
    }

    if (_source == SoundSource.system) {
      // On Android this asks "start recording or casting?" first.
      final sys = await SystemAudio.instance.start().timeout(
        const Duration(minutes: 2),
      );
      if (sys == null) throw _SystemAudioDenied();
      _listenDevice(sys);
    } else if (_source == SoundSource.both && !isAndroid) {
      await _addDeviceSound(m);
    }
    if (_source.usesMic) {
      // Auto: every recording starts unprocessed (best for recognition)
      // and moves to far mode only if voices turn out too quiet. A phone
      // without live text cannot tell, so it starts in far mode, as it does
      // when recording to a compressed file.
      final mode = _micModeNow = _micSetting != 'auto'
          ? _micSetting
          : isAndroid && provider == null
          ? 'far'
          : 'room';
      final stream = await _rec
          .startStream(
            micMode: mode,
            bluetooth: s.useBluetoothMic,
            title: title,
            text: text,
          )
          .timeout(const Duration(seconds: 15));
      _emit = emit;
      _listenMic(stream);
      // Android asks "start recording or casting?": the microphone already
      // records meanwhile, so nothing said is lost, and a no only leaves the
      // device sound out.
      if (_source == SoundSource.both && isAndroid) {
        unawaited(_addDeviceSound(m));
      }
    } else {
      // No microphone to set the pace: a clock takes the device sound
      // in real time, with silence where nothing played.
      await _rec.keepAlive(title: title, text: text);
      final clock = Stopwatch()..start();
      var sent = 0;
      _clock = Timer.periodic(const Duration(milliseconds: 100), (_) {
        final due =
            (clock.elapsedMicroseconds * liveSampleRate * 2 ~/ 1000000) & ~1;
        final n = due - sent;
        sent = due;
        if (n <= 0) return;
        final pcm = _mixer.tick(n);
        if (_paused || _stopping) return;
        emit(pcm, null);
      });
    }
  }

  void _listenDevice(Stream<Uint8List> sys) {
    _mixer.clear();
    _sysSub = sys.listen((pcm) {
      if (!_paused && !_stopping) _mixer.addSystem(pcm);
    });
  }

  /// Adds the device sound to the recording of [m]. When it is refused or
  /// fails, the recording goes on with the microphone alone and the screen
  /// offers to try again.
  Future<void> _addDeviceSound(Meeting m) async {
    if (_deviceAsking) return;
    final round = _round;
    _deviceAsking = true;
    Stream<Uint8List>? sys;
    try {
      sys = await SystemAudio.instance.start();
    } catch (e) {
      debugPrint('device sound failed to start: $e');
    }
    _deviceAsking = false;
    if (!mounted || _stopping || round != _round) {
      // Answered after the recording ended.
      if (sys != null) await SystemAudio.instance.stop();
      return;
    }
    if (sys == null) {
      _deviceOff ??= 'device_sound_off';
      if (_wanted == SoundSource.both) _source = SoundSource.mic;
    } else {
      _deviceOff = null;
      _source = _wanted;
      _listenDevice(sys);
    }
    // Once some device sound was recorded, the meeting keeps saying so.
    if (_deviceOff != 'device_sound_lost') m.soundSource = _source.name;
    setState(() {});
    await MeetingStore.instance
        .save(m)
        .catchError((Object e) => debugPrint('save failed: $e'));
  }

  /// Once a second: Android can end the device sound by itself, e.g. when
  /// the user taps "stop sharing" or, on some versions, locks the screen.
  Future<void> _watchDeviceSound() async {
    final sub = _sysSub;
    if (sub == null || _deviceAsking || _stopping || !_source.usesSystem) {
      return;
    }
    if (await SystemAudio.instance.capturing()) return;
    if (!mounted || _stopping || _sysSub != sub) return;
    _sysSub = null;
    await sub.cancel();
    await SystemAudio.instance.stop();
    if (!mounted || _stopping) return;
    setState(() {
      _deviceOff = 'device_sound_lost';
      if (_wanted == SoundSource.both) _source = SoundSource.mic;
    });
    if (!_alerting) {
      await _rec.notify(title: t('recording'), text: t('device_sound_lost'));
    }
  }

  double _peakMicDb = -160;
  double _peakSysDb = -160;

  void Function(
    Uint8List pcm,
    double? micDb, {
    Uint8List? micPart,
    Uint8List? sysPart,
  })?
  _emit;

  void _listenMic(Stream<Uint8List> stream) {
    _micSeen
      ..reset()
      ..start();
    _pcmSub = stream.listen(
      (pcm) {
        _micSeen.reset();
        final emit = _emit;
        if (_paused || _stopping || emit == null) return;
        // Sound the microphone did not send (it was taken away, or opened
        // again) is filled with silence, so the file, the live transcript
        // and the meeting clock keep the same times.
        final behind = _micBehindSec();
        if (behind > 1.5) {
          var n = ((behind - .2) * liveSampleRate).round() * 2;
          while (n > 0) {
            final piece = math.min(n, liveSampleRate * 2);
            emit(Uint8List(piece), -160);
            n -= piece;
          }
        }
        if (_source.usesSystem) {
          final r = _mixer.mix(pcm, gate: _echo);
          // The level of the microphone itself, so its echo being turned
          // down never reads as a lost microphone.
          emit(r.mixed, pcmDb(pcm), micPart: r.mic, sysPart: r.system);
        } else {
          // Kept apart too, for when device sound joins or has left.
          emit(pcm, pcmDb(pcm), micPart: pcm);
        }
      },
      onError: (Object e) => debugPrint('microphone stream error: $e'),
      onDone: () => debugPrint('microphone stream ended'),
    );
  }

  /// Sends [behind] seconds (less a little, for the microphone's next
  /// chunk) of device sound alone.
  void _fillWithSystem(double behind) {
    final emit = _emit;
    if (emit == null) return;
    var n = ((behind - .2) * liveSampleRate).round() * 2;
    while (n > 0) {
      final piece = math.min(n, liveSampleRate * 2);
      final sys = _mixer.tick(piece);
      emit(sys, -160, sysPart: sys);
      n -= piece;
    }
  }

  /// Seconds the microphone's sound is behind the meeting clock.
  double _micBehindSec() {
    final wav = _wav;
    if (wav == null) return 0;
    return _watch.elapsedMicroseconds / 1e6 - wav.seconds;
  }

  /// Once a second: when the microphone sends nothing at all (another app
  /// took it, or its stream ended), the level reads as silence so the
  /// "microphone lost" warning shows, and after a few seconds the
  /// microphone is opened again.
  void _watchMicStream() {
    if (_wav == null || !_source.usesMic || _paused || _stopping) return;
    var behind = _micBehindSec();
    if (_source.usesSystem && behind > 1.5) {
      // Mic and device sound mixed, and the microphone stopped sending: the
      // device sound (the online meeting) goes on by itself, so the file and
      // the live transcript do not stop while the microphone is lost.
      _fillWithSystem(behind);
      behind = _micSeen.elapsedMilliseconds / 1000;
    }
    if (behind < 3) return;
    _onLevel(-160, micDb: -160);
    if (behind > 6 &&
        !_restarting &&
        DateTime.now().difference(_lastRestart).inSeconds > 15) {
      _restartMic();
    }
  }

  /// Microphone mode the open stream uses; null before it opens.
  String? _micModeNow;

  /// Seconds in a row the live transcript has heard only quiet voices.
  int _quietSec = 0;

  /// Set when the user undid an automatic switch: not switched again in
  /// this meeting.
  bool _farUndone = false;

  /// Whether the microphone can be switched to "far" mode now: it is
  /// open as a stream and not already in that mode.
  bool get _canSwitchToFar =>
      _wav != null &&
      _source.usesMic &&
      !_paused &&
      !_stopping &&
      !_restarting &&
      (_micModeNow ?? _micSetting) != 'far';

  /// Once a second: in auto mode, voices that stay too quiet for
  /// [_autoFarAfterSec] seconds move the microphone to far mode for this
  /// recording, with an Undo. Nothing is saved: the next recording starts
  /// again from what it hears.
  static const _autoFarAfterSec = 8;
  void _watchQuietVoices() {
    final live = _live;
    if (live == null ||
        _farUndone ||
        _micSetting != 'auto' ||
        !_canSwitchToFar ||
        !live.quietInput) {
      _quietSec = 0;
      return;
    }
    if (++_quietSec < _autoFarAfterSec) return;
    _quietSec = 0;
    _switchMic('far', auto: true);
  }

  /// Reopens the microphone in [mode] for this recording, without
  /// stopping it. The mode chosen in Settings is left as it is.
  Future<void> _switchMic(String mode, {bool auto = false}) async {
    final before = _micModeNow ?? _micSetting;
    if (mode == before || _restarting) return;
    _micModeNow = mode;
    if (mounted) setState(() {});
    _restarting = true;
    _lastRestart = DateTime.now();
    try {
      await _pcmSub?.cancel();
      final stream = await _rec
          .restartStream(micMode: mode)
          .timeout(const Duration(seconds: 15));
      if (_stopping) return;
      _listenMic(stream);
      debugPrint('microphone switched to $mode mode');
    } catch (e) {
      debugPrint('microphone switch to $mode failed: $e');
      // Open it again as it was, so the recording goes on.
      _restarting = false;
      if (!_stopping) await _restartMic();
    } finally {
      _restarting = false;
    }
    if (auto && mounted && !_stopping) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(t('mic_far_auto_done')),
            duration: const Duration(seconds: 8),
            action: SnackBarAction(
              label: t('undo'),
              onPressed: () {
                _farUndone = true;
                _switchMic(before);
              },
            ),
          ),
        );
    }
  }

  Future<void> _restartMic() async {
    _restarting = true;
    _lastRestart = DateTime.now();
    try {
      await _pcmSub?.cancel();
      final stream = await _rec.restartStream().timeout(
        const Duration(seconds: 15),
      );
      if (_stopping) return;
      _listenMic(stream);
      debugPrint('microphone opened again');
    } catch (e) {
      debugPrint('microphone restart failed: $e');
    } finally {
      _restarting = false;
    }
  }

  /// Every 30 seconds: warns when the storage holds less than half an hour
  /// more, and stops and saves the meeting before it is completely full.
  Future<void> _checkStorage() async {
    if (_stopping) return;
    final free = await MicPlatform.freeBytes();
    if (free == null || !mounted) return;
    final left = minutesLeft(free, _bytesPerSec);
    setState(() => _minutesLeft = left);
    if (left < stopMinutes) {
      await _stopForStorage();
      return;
    }
    if (left < warnMinutes && !_storageWarned && !_alerting) {
      _storageWarned = true;
      await _rec.notify(
        title: t('storage_low_title'),
        text: t('storage_low').replaceAll('{min}', '$left'),
      );
    }
  }

  /// The storage is (almost) full: stops recording, keeps everything
  /// recorded so far and processes it as usual.
  Future<void> _stopForStorage() async {
    final m = _meeting;
    if (m == null || _stopping) return;
    await Notify.show(
      meetingId: m.id,
      title: t('storage_stopped_title'),
      text: t('storage_stopped'),
    );
    await _stop();
  }

  void _onLive() {
    final live = _live;
    if (live == null || !mounted) return;
    // Warn in the notification when live transcription drops: the screen
    // is often off during a meeting. Recording itself goes on.
    final ok = live.connected || !live.failing;
    if (ok != _liveWasConnected && !_alerting) {
      _liveWasConnected = ok;
      _rec.notify(
        title: t('recording'),
        text: ok ? t('live_notif_text') : t('live_offline'),
      );
    }
    setState(() {});
    // One callback per frame at most: with the screen off no frame is drawn,
    // and an hour of updates must not pile up waiting for one.
    if (_scroll.hasClients && !_scrollQueued) {
      _scrollQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollQueued = false;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  bool _scrollQueued = false;

  /// Shows the sound level [db]. The "microphone lost" warning watches
  /// [micDb] (the microphone alone) when the sound is mixed, and is off when
  /// only device sound is recorded, which is often silent for a while.
  void _onLevel(double db, {double? micDb, double? systemDb}) {
    // dBFS (-160..0) to 0..1. From -70 dB, so a quiet but working input
    // still moves a little and is not mistaken for a broken one.
    final v = ((db + 70) / 70).clamp(0.0, 1.0);
    if (!_paused) {
      _levelReadings++;
      final now = _watch.elapsed.inMilliseconds / 1000;
      _speech.add(math.max(0, now - .2), db);
      _quiet.add(now, db: db, systemDb: systemDb);
    }
    if (!_paused && _source.usesMic) {
      _silence.add(
        _watch.elapsed.inMilliseconds / 1000,
        db: micDb ?? db,
        inCall: _micHint.inCall,
        silenced: _micHint.silenced,
      );
      _updateAlert();
    }
    if (!mounted) return;
    setState(() {
      _levels.removeAt(0);
      _levels.add(v);
    });
  }

  /// The microphone is off, but the online meeting is being recorded.
  bool get _micMuted =>
      _silence.alerting &&
      mutedInMeeting(
        _source,
        reason: _silence.reason,
        systemQuiet: _quiet.systemQuiet,
      );

  /// Warns on screen and in the notification while the microphone is dead,
  /// since the screen is often off during a meeting.
  void _updateAlert() {
    final on = _silence.alerting && !_micMuted;
    if (on == _alerting) return;
    _alerting = on;
    _rec.notify(
      title: on ? t('mic_lost_title') : t('recording'),
      text: on ? _micLostText() : t('notif_text'),
    );
  }

  /// Why the microphone hears nothing. For a call, what to do about it:
  /// turn on the "record during calls" helper, or other ways when the
  /// phone blocks the microphone even so.
  String _micLostText() {
    final reason = _silence.reason;
    if (reason != 'call' || !isAndroid || isPlayEdition) {
      // On a computer there is no quick panel with a microphone switch.
      if (isDesktop && reason == 'no_signal') return t('quiet_mic');
      return t('mic_lost_$reason');
    }
    return t(
      _micHint.callHelper ? 'mic_lost_call_blocked' : 'mic_lost_call_fix',
    );
  }

  void _openCallGuide() =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const CallGuideScreen()));

  Future<void> _togglePause() async {
    if (!_paused) {
      _silence.finish(_watch.elapsed.inMilliseconds / 1000);
      _updateAlert();
    }
    if (_paused) {
      _mixer.clear();
      if (_source.usesMic) await _rec.resume();
      _quiet.restart(_watch.elapsed.inMilliseconds / 1000);
      _micSeen.reset();
      _watch.start();
    } else {
      if (_source.usesMic) await _rec.pause();
      _watch.stop();
    }
    setState(() => _paused = !_paused);
    RecordingHost.instance.paused.value = _paused;
  }

  /// Switches the spoken language from now on: kept on the meeting with
  /// the time, and live transcription starts a new session in it.
  Future<void> _switchLang(String lang) async {
    final m = _meeting;
    if (lang == _lang || _stopping) return;
    setState(() => _lang = lang);
    _setup?.meetingLang = lang;
    final s = Settings.instance;
    if (lang == s.quickLangA || lang == s.quickLangB) {
      unawaited(s.set('quickLang', lang));
    }
    if (m == null) return;
    final at = _watch.elapsed.inMilliseconds / 1000;
    final list = m.langSwitches;
    // Taps a moment apart are one change, not several.
    while (list.isNotEmpty && at - list.last.at < 3) {
      list.removeLast();
    }
    if (list.isEmpty && at < 3) {
      m.meetingLang = lang;
    } else if (m.langAt(at) != lang) {
      list.add(LangSwitch(at: at, lang: lang));
    }
    final name = meetingLangName(lang);
    var note = t('quick_lang_switched').replaceAll('{lang}', name);
    final live = _live;
    if (live != null) {
      if (live.provider == 'local' &&
          !await LocalPacks.instance.readyFor(lang)) {
        note = t('quick_lang_no_pack').replaceAll('{lang}', name);
      }
      // Every provider is held to the languages its session began with.
      live.renew();
    }
    // The pack a new language or mix needs is fetched by itself; live text
    // goes on with it once it is there.
    unawaited(prefetchPackFor(lang));
    MeetingStore.instance
        .save(m)
        .catchError((Object e) => debugPrint('save failed: $e'));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 2), content: Text(note)),
      );
  }

  /// Any other language or mix, for the rest of the recording.
  Future<void> _pickLang() async {
    final v = await pickMeetingLang(context, t('meeting_lang'), _lang);
    if (v != null && mounted) await _switchLang(v);
  }

  /// Many languages make a wide switch: it gets smaller rather than push
  /// Stop off the screen.
  Widget _langSwitch() => FittedBox(
    fit: BoxFit.scaleDown,
    child: LiveLangSwitch(
      current: _lang,
      started: _meeting?.meetingLang ?? _lang,
      onChanged: _stopping ? null : _switchLang,
      onMore: _stopping ? null : _pickLang,
    ),
  );

  /// Closes the recording that [_stop] left running, once the screen is gone.
  Future<void>? _finishing;

  /// Stop: leaves the screen at once. Closing the files, the last words of
  /// live transcription and saving go on in the background (the meeting
  /// shows as "saving" in the list), then processing starts by itself.
  Future<void> _stop() async {
    final m = _meeting;
    if (m == null || _stopping) return;
    setState(() => _stopping = true);
    _watch.stop();
    _ticker?.cancel();
    _micPoll?.cancel();
    _storageTimer?.cancel();
    _ampSub?.cancel();
    _silence.finish(_watch.elapsed.inMilliseconds / 1000);
    m.durationSec = _watch.elapsed.inSeconds;
    m.micGaps = List.of(_silence.gaps);
    // Kept only when the levels were read through most of the recording;
    // otherwise silence cannot be told from a level that never came.
    m.voiced = voiceGateEnabled && _levelReadings >= m.durationSec * 2.5
        ? _speech.rounded()
        : null;
    final notes = _notes;
    if (notes != null) {
      // What was noted so far; the last stretch is done after the meeting.
      notes.close();
      m.liveChunks = List.of(notes.chunks);
      _notes = null;
    }
    // The screen goes away now: it must not be redrawn by late updates.
    _live?.removeListener(_onLive);
    Pipeline.instance.beginSaving(m.id);
    _finishing = _finish(m);
    if (mounted) RecordingHost.instance.end(m.id);
  }

  Future<void> _finish(Meeting m) async {
    var saved = false;
    try {
      try {
        await _rec.stop().timeout(const Duration(seconds: 15));
      } catch (e) {
        // Keep what was written; the file is still processed.
        debugPrint('recorder stop failed: $e');
      }
      _clock?.cancel();
      await _sysSub?.cancel();
      await SystemAudio.instance.stop();
      await _pcmSub?.cancel();
      await _wav?.close().catchError((_) {});
      await _levelsOut?.close();
      final live = _live;
      if (live != null) {
        // The last words arrive a moment after the sound.
        await live.finish().catchError((_) {});
        m.segments = List.of(live.lines);
        m.liveGaps = List.of(live.gaps);
        m.livePending = true;
        live.cancel();
      }
      m.status = MeetingStatus.recorded;
      await MeetingStore.instance.save(m);
      saved = true;
    } catch (e) {
      debugPrint('saving the meeting failed: $e');
    } finally {
      // A new recording may have started meanwhile.
      if (RecordScreen.activeId == m.id) RecordScreen.activeId = null;
    }
    if (saved &&
        Settings.instance.autoProcess &&
        !RecordingHost.instance.closing) {
      Pipeline.instance.process(m.id);
    } else {
      Pipeline.instance.endSaving(m.id);
    }
  }

  /// Back: the recording goes on behind the app's other pages. Before it
  /// started (e.g. the microphone was refused) there is nothing to keep.
  void _leave() {
    final host = RecordingHost.instance;
    if (_meeting == null && !_stopping) {
      host.end(null);
    } else {
      host.hide();
    }
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('discard_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('discard')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _teardown();
    if (mounted) RecordingHost.instance.end(null);
  }

  /// Ends the recording and moves what was recorded to the trash.
  Future<void> _teardown() async {
    _round++;
    _watch.stop();
    final live = _live;
    _notes?.close();
    _live?.removeListener(_onLive);
    _live?.cancel();
    _clock?.cancel();
    await _sysSub?.cancel();
    await SystemAudio.instance.stop();
    await _pcmSub?.cancel();
    await _wav?.close().catchError((_) {});
    await _levelsOut?.close();
    // Stopped, not cancelled: cancelling removes the file.
    try {
      await _rec.stop().timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('recorder stop failed: $e');
    }
    _ticker?.cancel();
    _micPoll?.cancel();
    _storageTimer?.cancel();
    _ampSub?.cancel();
    final m = _meeting;
    if (m != null) {
      // Ready to be processed, should the user take it back.
      final secs = _watch.elapsed.inSeconds;
      m
        ..durationSec = secs
        ..status = MeetingStatus.recorded;
      if (live != null) {
        m
          ..segments = List.of(live.lines)
          ..livePending = true
          // The last words had not come back yet.
          ..liveGaps = [
            ...live.gaps,
            if (secs > 0)
              MicGap(
                start: (secs - 10).clamp(0, secs).toDouble(),
                end: secs.toDouble(),
                reason: 'live',
              ),
          ];
      }
      try {
        await MeetingStore.instance.save(m);
        await MeetingStore.instance.trash(m.id);
      } catch (e) {
        // It stays in the list, where it can be deleted again.
        debugPrint('discard failed: $e');
      }
    }
    RecordScreen.activeId = null;
    _meeting = null;
  }

  /// Starts over recording both the microphone and the device's sound:
  /// for an online meeting whose other people were not being recorded.
  Future<void> _restartWithBoth() async {
    if (_meeting == null || _stopping) return;
    if (_watch.elapsed.inSeconds > 60) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(t('quiet_restart_confirm')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('quiet_restart')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    _setup?.source = SoundSource.both.name;
    await _teardown();
    _watch
      ..stop()
      ..reset();
    _mixer.clear();
    _live = null;
    _notes = null;
    _wav = null;
    _levelsOut = null;
    _echo = EchoGate();
    _emit = null;
    _pcmSub = null;
    _sysSub = null;
    _paused = false;
    _alerting = false;
    _levelReadings = 0;
    _silence = SilenceWatch();
    _quiet = QuietWatch();
    _speech = SpeechMap();
    _levels.fillRange(0, _levels.length, 0);
    if (!mounted) return;
    setState(() {});
    await _start();
  }

  /// What to tell the user when the recording hears nothing, or null.
  String? _quietHint() {
    if (_meeting == null || _paused || _stopping) return null;
    // The lost microphone is told below, unless nothing at all is heard.
    if (_alerting &&
        (_source != SoundSource.both || _silence.reason != 'no_signal')) {
      return null;
    }
    switch (_source) {
      case SoundSource.mic:
        // On a phone the microphone is the only way to hear a call, and a
        // quiet room is normal; on a computer the meeting is usually online.
        if (isAndroid || !_quiet.quiet) return null;
        return t(
          _systemOk && _deviceOff == null ? 'quiet_mic_only_win' : 'quiet_mic',
        );
      case SoundSource.both:
        // A meeting in the room has no device sound: warn only when
        // nothing at all is heard.
        if (!_quiet.quiet || !_quiet.systemQuiet) return null;
        return t('quiet_both');
      case SoundSource.system:
        if (!_quiet.systemQuiet) return null;
        return t(isAndroid ? 'quiet_system_android' : 'quiet_system_win');
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _micPoll?.cancel();
    _storageTimer?.cancel();
    _ampSub?.cancel();
    _notes?.close();
    _live?.removeListener(_onLive);
    _scroll.dispose();
    final finishing = _finishing;
    if (finishing != null) {
      // Stopped: the recording is still being closed and saved.
      finishing.whenComplete(_rec.dispose);
    } else {
      _pcmSub?.cancel();
      _clock?.cancel();
      _sysSub?.cancel();
      SystemAudio.instance.stop();
      _levelsOut?.close();
      _live?.cancel();
      _rec.dispose();
    }
    super.dispose();
  }

  /// The clock, messages and live text above, the buttons always in sight
  /// below. Without live text the upper part is centred, and scrolls when
  /// the window is too low for it.
  Widget _withControls({
    required List<Widget> children,
    required List<Widget> controls,
  }) => Column(
    children: [
      Expanded(
        child: _live != null
            ? Column(children: children)
            : Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: children,
                  ),
                ),
              ),
      ),
      ...controls,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 640;
    return PopScope(
      // Back keeps recording and shows the rest of the app; only Stop or
      // Discard end the recording, so nothing is lost by accident.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: t('rec_minimize'),
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: _leave,
          ),
          title: Text(_paused ? t('paused') : t('recording')),
        ),
        body: Readable(
          child: SafeArea(
            child: _error != null
                ? _ErrorView(
                    message: _error!,
                    micDenied: _micDenied,
                    onRetry: () {
                      setState(() {
                        _error = null;
                        _micDenied = false;
                      });
                      _start();
                    },
                  )
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: _withControls(
                      children: [
                        if (_live != null) const SizedBox(height: 4),
                        Text(
                          fmtTime(_watch.elapsed.inSeconds),
                          style:
                              (_live == null
                                      ? Theme.of(context).textTheme.displayLarge
                                      : Theme.of(context)
                                            .textTheme
                                            .displaySmall)
                                  ?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                        ),
                        SizedBox(height: _live == null ? 24 : 8),
                        SizedBox(
                          height: _live == null ? 80 : 40,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: _levels
                                .map(
                                  (v) => Expanded(
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 1,
                                      ),
                                      height: math.max(
                                        3,
                                        v * (_live == null ? 80 : 40),
                                      ),
                                      decoration: BoxDecoration(
                                        color: _paused
                                            ? scheme.outline
                                            : scheme.primary,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        // One line either way: small screens have no room
                        // to spare above the live text.
                        if ((_deviceOff, _meeting) case (final off?, final m?))
                          _DeviceSoundOff(
                            text: t(off),
                            onAdd: _paused || _stopping || _deviceAsking
                                ? null
                                : () => _addDeviceSound(m),
                          )
                        else
                          Text(
                            '${t('sound_source')}: ${t('source_${_source.name}')}',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        if (_meeting case final m?)
                          ActionChip(
                            avatar: const Icon(
                              Icons.article_outlined,
                              size: 18,
                            ),
                            label: Text(
                              t(
                                'type_${m.meetingType ?? Settings.instance.meetingType}',
                              ),
                            ),
                            tooltip: t('meeting_type'),
                            onPressed: () async {
                              final type = await pickMeetingType(
                                context,
                                m.meetingType ?? Settings.instance.meetingType,
                              );
                              if (type == null || !mounted) return;
                              setState(() => m.meetingType = type);
                              _setup?.meetingType = type;
                              MeetingStore.instance
                                  .save(m)
                                  .catchError(
                                    (Object e) => debugPrint('save failed: $e'),
                                  );
                            },
                          ),
                        const SizedBox(height: 8),
                        if (_quietHint() case final hint?)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.hearing_disabled,
                                      color: scheme.onTertiaryContainer,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        hint,
                                        style: TextStyle(
                                          color: scheme.onTertiaryContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_source == SoundSource.mic &&
                                    _systemOk &&
                                    _deviceOff == null &&
                                    !isAndroid)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: _restartWithBoth,
                                      child: Text(t('quiet_restart')),
                                    ),
                                  ),
                              ],
                            ),
                          )
                        else if (_alerting)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.mic_off,
                                  color: scheme.onErrorContainer,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _micLostText(),
                                        style: TextStyle(
                                          color: scheme.onErrorContainer,
                                        ),
                                      ),
                                      if (isAndroid &&
                                          !isPlayEdition &&
                                          _silence.reason == 'call')
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton(
                                            key: const ValueKey('call_fix'),
                                            onPressed: _openCallGuide,
                                            child: Text(
                                              t(
                                                _micHint.callHelper
                                                    ? 'call_guide_open'
                                                    : 'call_helper_enable',
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (!_paused && _micMuted)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.mic_off,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  t('mic_muted_ok'),
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else if (isAndroid &&
                            !_paused &&
                            _source.usesMic &&
                            _micHint.inCall &&
                            _micHint.callHelper &&
                            !_micHint.speaker)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.volume_up,
                                  color: scheme.onTertiaryContainer,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    t('call_speaker_hint'),
                                    style: TextStyle(
                                      color: scheme.onTertiaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_minutesLeft != null &&
                            _minutesLeft! < warnMinutes)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.sd_card_alert,
                                  color: scheme.onErrorContainer,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    t('storage_low')
                                        .replaceAll('{min}', '$_minutesLeft'),
                                    style: TextStyle(
                                      color: scheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_live == null && _liveOff != null)
                          _LiveOffCard(reason: _liveOff!, lang: _lang)
                        else if (_live == null)
                          Text(
                            t('keep_screen'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (_live != null && _liveStandIn)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              t('live_stand_in')
                                  .replaceAll('{x}', _langName(_lang))
                                  .replaceAll(
                                    '{p}',
                                    liveLabel(_live!.provider),
                                  ),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        if (_live != null)
                          Expanded(
                            child: LiveTranscriptView(
                              live: _live!,
                              scroll: _scroll,
                              notes: _notes,
                              onFarMic: _canSwitchToFar && _micSetting != 'auto'
                                  ? () => _switchMic('far')
                                  : null,
                            ),
                          ),
                      ],
                      controls: [
                        const SizedBox(height: 12),
                        // On a phone the languages need a row of their own.
                        if (!wide) ...[
                          _langSwitch(),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            IconButton.outlined(
                              iconSize: 32,
                              tooltip: t('discard'),
                              onPressed: _meeting == null ? null : _discard,
                              icon: const Icon(Icons.delete_outline),
                            ),
                            if (wide) Flexible(child: _langSwitch()),
                            IconButton.filled(
                              iconSize: 48,
                              tooltip: _paused ? t('resume') : t('pause'),
                              onPressed: _meeting == null ? null : _togglePause,
                              icon: Icon(_paused ? Icons.mic : Icons.pause),
                            ),
                            if (wide)
                              // Room for the name on the button itself.
                              FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 56),
                                ),
                                onPressed: _meeting == null || _stopping
                                    ? null
                                    : _stop,
                                icon: const Icon(Icons.stop, size: 28),
                                label: Text(t('stop_and_process')),
                              )
                            else
                              IconButton.filledTonal(
                                iconSize: 32,
                                tooltip: t('stop_and_process'),
                                onPressed: _meeting == null || _stopping
                                    ? null
                                    : _stop,
                                icon: const Icon(Icons.stop),
                              ),
                          ],
                        ),
                        if (!wide) ...[
                          const SizedBox(height: 8),
                          Text(
                            t('stop_and_process'),
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                          const SizedBox(height: 24),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

String _langName(String lang) => meetingLangName(lang);

/// Says, while recording, why no words show live and how to have them
/// next time. The meeting is still transcribed after it ends.
class _LiveOffCard extends StatelessWidget {
  const _LiveOffCard({required this.reason, required this.lang});
  final LiveOff reason;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = switch (reason) {
      LiveOff.off => t('live_off_off'),
      LiveOff.noKey => t('live_off_key'),
      LiveOff.noPack => t('live_off_pack').replaceAll('{x}', _langName(lang)),
      LiveOff.limit => t('live_off_limit'),
    };
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.subtitles_off_outlined, color: scheme.tertiary),
              const SizedBox(width: 12),
              Expanded(child: Text(text)),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => reason == LiveOff.noPack
                      ? const LanguagePacksScreen()
                      : const SettingsScreen(),
                ),
              ),
              child: Text(
                reason == LiveOff.noPack ? t('download') : t('live_off_fix'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Why recording could not start, with a way out: Android no longer asks
/// for a microphone permission refused twice, so the user must turn it on
/// in the app's settings page.
class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.micDenied,
    required this.onRetry,
  });
  final String message;
  final bool micDenied;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (micDenied) const Icon(Icons.mic_off, size: 48),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            alignment: WrapAlignment.center,
            children: [
              if (micDenied)
                FilledButton.icon(
                  onPressed: MicPlatform.openAppSettings,
                  icon: const Icon(Icons.settings),
                  label: Text(t('open_app_settings')),
                ),
              OutlinedButton(onPressed: onRetry, child: Text(t('retry'))),
            ],
          ),
        ],
      ),
    ),
  );
}

/// What live transcription heard so far, newest at the bottom, with the
/// words still being heard in grey and the connection state on top.
class LiveTranscriptView extends StatelessWidget {
  const LiveTranscriptView({
    super.key,
    required this.live,
    required this.scroll,
    this.notes,
    this.onFarMic,
  });
  final LiveTranscriber live;
  final ScrollController scroll;

  /// Switches the microphone to "far" mode; offered while voices arrive
  /// too quiet. Null when it cannot be switched.
  final VoidCallback? onFarMic;

  /// Notes made while recording, shown as a draft summary on demand.
  final RollingNotes? notes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final lines = live.lines;
    final ok = live.connected || !live.failing;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: Row(
              children: [
                Icon(
                  !ok
                      ? Icons.cloud_off
                      : live.reconnecting
                      ? Icons.sync
                      : Icons.subtitles_outlined,
                  size: 18,
                  color: ok ? scheme.primary : scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    !ok
                        ? t('live_offline')
                        : live.reconnecting
                        ? t('live_reconnecting')
                        : live.quietInput
                        ? '${t('live_on').replaceAll('{p}', liveLabel(live.provider))} · ${t('live_quiet')}'
                        : t('live_on')
                              .replaceAll('{p}', liveLabel(live.provider)),
                    style: text.labelMedium?.copyWith(
                      color: ok ? null : scheme.error,
                    ),
                  ),
                ),
                if (notes case final n?)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: n.chunks.isEmpty
                        ? null
                        : () => showDraftSummary(context, n.chunks),
                    icon: n.busy
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notes, size: 18),
                    label: Text(
                      n.chunks.isEmpty
                          ? t('draft_summary')
                          : '${t('draft_summary')} (${n.chunks.length})',
                    ),
                  ),
              ],
            ),
          ),
          if (onFarMic != null && live.quietInput)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onFarMic,
                  icon: const Icon(Icons.hearing, size: 18),
                  label: Text(t('mic_far_switch')),
                ),
              ),
            ),
          Expanded(
            child: lines.isEmpty && live.interim.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        t('live_waiting'),
                        textAlign: TextAlign.center,
                        style: text.bodySmall,
                      ),
                    ),
                  )
                : ListView(
                    controller: scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                    children: [
                      if (live.interim.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            live.interim,
                            style: text.bodyMedium?.copyWith(
                              color: scheme.outline,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      for (final l in lines.reversed.take(200))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                if (liveHasSpeakers(live.provider))
                                  TextSpan(
                                    text: '${l.speaker}  ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: scheme.primary,
                                    ),
                                  ),
                                TextSpan(text: l.text),
                              ],
                            ),
                            style: text.bodyMedium,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Says the recording goes on without the device's sound, with a button to
/// add it.
class _DeviceSoundOff extends StatelessWidget {
  const _DeviceSoundOff({required this.text, required this.onAdd});

  final String text;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.tertiary,
            ),
          ),
        ),
        TextButton(
          key: const ValueKey('device_sound_add'),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: theme.textTheme.labelMedium,
          ),
          onPressed: onAdd,
          child: Text(t('device_sound_add')),
        ),
      ],
    );
  }
}

/// The user said no to Android's "start recording or casting" question.
class _SystemAudioDenied implements Exception {}

/// The notes made while recording, as a draft summary: one block per
/// stretch of about 10 minutes, with its topics.
void showDraftSummary(BuildContext context, List<LiveChunk> chunks) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraftSummary(chunks: chunks, scrollable: true),
  );
}

class DraftSummary extends StatelessWidget {
  const DraftSummary({
    super.key,
    required this.chunks,
    this.scrollable = false,
  });
  final List<LiveChunk> chunks;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final children = <Widget>[
      Text(t('draft_summary'), style: text.titleMedium),
      const SizedBox(height: 4),
      Text(t('draft_summary_desc'), style: text.bodySmall),
      for (final c in chunks) ...[
        const SizedBox(height: 12),
        Text('${fmtTime(c.start)} - ${fmtTime(c.end)}', style: text.labelLarge),
        if (c.notes.isNotEmpty) SelectableText(c.notes),
        for (final x in c.topics)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 8),
            child: Text(
              '• ${fmtTime(x.start)} ${x.topic}'
              '${x.summary.isEmpty ? '' : ': ${x.summary}'}',
              style: text.bodySmall,
            ),
          ),
      ],
    ];
    if (!scrollable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: children,
        ),
      ),
    );
  }
}
