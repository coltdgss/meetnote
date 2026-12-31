import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart' show InputDevice;

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../legal.dart';
import '../models.dart';
import '../platform.dart';
import '../projects.dart';
import 'meeting_type_picker.dart';
import '../services/ai_translator.dart';
import '../services/auto_name.dart';
import '../services/channel_split.dart';
import '../services/account.dart' show Account, meetingKey;
import '../services/live_stt.dart';
import '../services/managed_listen.dart';
import '../services/live_translate.dart';
import '../services/local_speech.dart';
import '../services/my_context.dart';
import '../services/rolling.dart';
import '../services/speech_gate.dart';
import '../services/mic_devices.dart';
import '../services/mic_watch.dart';
import '../services/pipeline.dart';
import '../services/notify.dart';
import '../services/project_memory.dart';
import '../services/recorder.dart';
import '../services/record_habits.dart';
import '../services/second_language.dart';
import '../services/storage_guard.dart';
import '../services/system_audio.dart';
import '../services/term_pairs.dart';
import '../services/translate_packs.dart';
import '../services/translator.dart';
import '../services/wav_writer.dart';
import '../settings.dart';
import '../storage.dart';
import 'battery_guide.dart';
import 'call_guide.dart';
import 'lang_board.dart';
import 'language_packs_screen.dart';
import 'live_transcript_view.dart';
import 'settings_screen.dart';
import 'meeting_lang_picker.dart';
import 'mic_picker.dart';
import 'ready_tips.dart';
import 'recording_host.dart';
import 'term_pairs_screen.dart';
import 'speaker_offers.dart';
import 'translate_ui.dart';
import 'usage_ring.dart';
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

  /// Ends the online connection when a pause gets long.
  Timer? _rest;
  bool _stopping = false;
  String? _error;

  /// What the system said about [_error], for its details.
  String? _errorDetails;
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

  /// Translates the live lines while that is switched on.
  LiveTranslator? _translator;

  /// Names known for this meeting: they must not be translated.
  List<String> _names = const [];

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
  String _liveMode = 'online';

  /// The minutes of the plan ran out in this meeting, and that was said.
  bool _overSaid = false;

  /// The plan includes online transcription but has no minutes left, so this
  /// meeting is heard on the device.
  bool _startedOut = false;

  /// Whether the recording details above the live text are open. They fold
  /// back into their button by themselves, or on a touch anywhere else.
  bool _details = false;

  /// Whether the buttons lie over the live text now.
  bool _controlsShown = true;
  Timer? _detailsHide;

  /// The details and their button: a touch on either is not "elsewhere".
  final _detailsRegion = Object();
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
    Settings.instance.addListener(_onSettings);
    TranslatePacks.instance.addListener(_onTranslated);
    _starting = _start();
  }

  /// Done once recording runs or failed to start.
  Future<void>? _starting;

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
    if (!mounted) return;
    await maybeShowBatteryGuide(context);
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
      chosen: s.liveChoice,
      packReady:
          (s.liveChoice == 'local' || s.liveOverLimit) &&
          await LocalPacks.instance.readyFor(_lang),
      cloud: s.cloudLive,
      overLimit: s.liveOverLimit,
    );
    final liveProvider = live.provider;
    _liveOff = live.off;
    _liveStandIn =
        s.liveChoice == 'local' &&
        liveProvider != null &&
        liveProvider != 'local';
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
    // Left while it was starting: nothing may be recorded any more.
    if (!mounted) return;
    final typed = setup?.title.trim() ?? '';
    final m = Meeting(
      id: store.newId(),
      title: typed.isNotEmpty ? typed : '# ${timeName(now)}',
      autoTitle: typed.isNotEmpty ? null : timeName(now),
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
    if (source.usesMic) {
      final mics = await _lister.list(limit: const Duration(seconds: 3));
      _micsBefore = {for (final d in mics) d.id};
      _micsFailed.clear();
      _mic = chooseMic(mics, choice: s.micDevice);
    }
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
                bluetooth: micOverBluetooth(_mic),
                device: _mic,
              ),
              title: t('recording'),
              text: t('notif_text'),
            )
            .timeout(const Duration(seconds: 15));
      }
    } catch (e) {
      // Never show a "recording" screen that is not recording.
      debugPrint('recording failed to start: $e');
      await _undoStart(m);
      if (mounted) {
        _errorDetails = e is _SystemAudioDenied ? null : '$e';
        setState(
          () => _error = e is _SystemAudioDenied
              ? t('system_audio_denied')
              : t(source.usesSystem ? 'system_audio_failed' : 'record_failed'),
        );
      }
      return;
    }
    if (!mounted) {
      // Left while the microphone was opening: it must not go on listening
      // with no screen to stop it.
      await _undoStart(m);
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
          m.deviceSpans = live.deviceSpans;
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
      await _watchMics();
    });
    if (!raw) {
      _ampSub = _rec.amplitude().listen((a) => _onLevel(a.current));
    }
    setState(() {});
  }

  /// Closes whatever was opened for [m] before it was really recording, and
  /// leaves no trace of it.
  Future<void> _undoStart(Meeting m) async {
    if (RecordScreen.activeId == m.id) RecordScreen.activeId = null;
    // Another recording may have been started since this screen was left: the
    // notification and the device sound are that one's now.
    final other = !mounted && RecordingHost.instance.active;
    _notes?.close();
    _notes = null;
    _translator?.close();
    _translator = null;
    _live?.removeListener(_onLive);
    _live?.cancel();
    _clock?.cancel();
    await _sysSub?.cancel();
    if (!other) await SystemAudio.instance.stop();
    await _pcmSub?.cancel();
    await _wav?.close().catchError((_) {});
    await _levelsOut?.close();
    if (!other) await _rec.cancel().catchError((_) {});
    await MeetingStore.instance.delete(m.id);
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
        () {
          final terms = hearingTerms(s, m, memory);
          final c =
              isPlayEdition &&
                  provider == 'soniox' &&
                  RecordScreen.connectForTest == null
              ? (ManagedSonioxLive(
                  meeting: meetingKey(m.id),
                  position: () => _live?.seconds ?? 0,
                  language: _lang,
                  terms: terms,
                )..onOver = _onOver)
              : (RecordScreen.connectForTest ?? liveConnectionFor)(
                  provider,
                  s.key(Settings.keyFor(provider)) ?? '',
                  // Read at each new session, so a switch takes effect.
                  language: _lang,
                  terms: terms,
                );
          // Only while translation is on and its notice was read.
          if (_translator != null) {
            streamTranslation(
              c,
              spoken: translateSpoken(_lang),
              reader: translateReader(s),
              other: translateOther(s),
              terms: pairsFor(ProjectStore.instance.tree.projectOf(m.id)),
              topic: [
                for (final x in [m.prep?.name, m.prep?.purpose])
                  if (x != null && x.trim().isNotEmpty) x.trim(),
              ].join('. '),
            );
          }
          return c;
        },
        languages: () => spokenParts(_lang),
        standIn: !deviceStandsIn(s, provider)
            ? null
            : () => (RecordScreen.connectForTest ?? liveConnectionFor)(
                'local',
                '',
                language: _lang,
                terms: hearingTerms(s, m, memory),
              ),
      );
      live.addListener(_onLive);
      _startedOut =
          isPlayEdition &&
          s.onlineListen &&
          s.liveStt != 'off' &&
          Account.instance.hasOnline &&
          !Account.instance.canListen;
      _live = live;
      _names = {
        for (final a in m.attendees) a.name,
        for (final p in memory.people) p.name,
        ...s.knownPeople,
        for (final x in s.myContext.items)
          if (x.kind == ContextKind.name ||
              x.kind == ContextKind.person ||
              x.kind == ContextKind.company ||
              x.kind == ContextKind.partner)
            x.text,
      }.where((n) => n.trim().isNotEmpty).toList();
      _syncTranslator();
      _notes = RollingNotes.forLive(live, s, outputLang: writeLangFor(m, s));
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
      Future<Stream<Uint8List>> open() => _rec
          .startStream(
            micMode: mode,
            bluetooth: micOverBluetooth(_mic),
            device: _mic,
            title: title,
            text: text,
          )
          .timeout(const Duration(seconds: 15));
      Stream<Uint8List> stream;
      try {
        stream = await open();
      } catch (e) {
        final mic = _mic;
        if (mic == null) rethrow;
        // That microphone does not open: record with the device's own.
        debugPrint('microphone (${mic.type.name}) failed to start: $e');
        _micsFailed.add(mic.id);
        _mic = null;
        stream = await open();
      }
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

  final _lister = MicLister();

  /// The microphone asked for (null: the device's own pick), and the one
  /// Android says it records from.
  InputDevice? _mic;
  InputDevice? _micHeard;

  /// Ids of the microphones there when the recording started, and of those
  /// that did not open.
  Set<String> _micsBefore = {};
  final _micsFailed = <String>{};
  int _micTick = 0;
  bool _micsBusy = false;

  /// Every 3 seconds: a microphone plugged in while recording takes over,
  /// and when it is unplugged the device's own goes on.
  Future<void> _watchMics({bool now = false}) async {
    if (!now && ++_micTick % 3 != 0) return;
    if (_micsBusy) return;
    _micsBusy = true;
    try {
      bool idle() =>
          !mounted ||
          _stopping ||
          _paused ||
          _restarting ||
          _meeting == null ||
          !_source.usesMic;
      if (idle()) return;
      final mics = await _lister.list(limit: const Duration(seconds: 3));
      final heard = await MicPlatform.recordingFrom();
      if (mics.isEmpty || idle()) return;
      if (heard != _micHeard) setState(() => _micHeard = heard);
      final ids = {for (final d in mics) d.id};
      // Plugged in again counts as new.
      _micsBefore = _micsBefore.intersection(ids);
      _micsFailed.removeWhere((id) => !ids.contains(id));
      final next = chooseMic(
        mics,
        choice: Settings.instance.micDevice,
        before: _micsBefore,
        failed: _micsFailed,
      );
      if (next?.id == _mic?.id) return;
      final gone = _mic != null && !ids.contains(_mic!.id);
      if (next == null && gone) {
        // The recorder has moved to the device's own microphone by itself.
        setState(() => _mic = null);
        _rec.useMic(null, bluetooth: micOverBluetooth(null));
        _say(t('mic_dev_lost'));
      } else if (_wav != null) {
        await _useMic(next);
      }
    } finally {
      _micsBusy = false;
    }
  }

  /// Moves the recording to [mic] without stopping it.
  Future<void> _useMic(InputDevice? mic) async {
    setState(() {
      _mic = mic;
      _micHeard = null;
    });
    _quietSec = 0;
    _rec.useMic(mic, bluetooth: micOverBluetooth(mic));
    if (await _restartMic()) {
      _say(t('mic_dev_switched').replaceAll('{x}', micName(mic)));
      return;
    }
    if (mic == null || !mounted || _stopping) return;
    _micsFailed.add(mic.id);
    setState(() => _mic = null);
    _rec.useMic(null, bluetooth: micOverBluetooth(null));
    await _restartMic();
    _say(t('mic_dev_failed').replaceAll('{x}', micName(mic)));
  }

  void _say(String text, {int seconds = 4}) {
    if (!mounted || _stopping) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: Duration(seconds: seconds),
        ),
      );
  }

  /// The microphone in use; a tap picks another, also while recording. A
  /// recording straight to a compressed file keeps the one it began with.
  Widget _micChip() => ActionChip(
    key: const ValueKey('mic_chip'),
    avatar: const Icon(Icons.mic_none, size: 18),
    label: Text(
      micName(_micHeard ?? _mic),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    tooltip: t('mic_dev'),
    onPressed: _wav == null || _stopping
        ? null
        : () async {
            if (!await pickMicDevice(context)) return;
            _micsFailed.clear();
            await _watchMics(now: true);
          },
  );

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

  /// Opens the microphone again; whether it did.
  Future<bool> _restartMic() async {
    _restarting = true;
    _lastRestart = DateTime.now();
    try {
      await _pcmSub?.cancel();
      final stream = await _rec.restartStream().timeout(
        const Duration(seconds: 15),
      );
      if (_stopping) return true;
      _listenMic(stream);
      debugPrint('microphone opened again');
      return true;
    } catch (e) {
      debugPrint('microphone restart failed: $e');
      return false;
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

  /// The notice is being shown before the first translation ever.
  bool _noticing = false;

  Future<void> _firstNotice() async {
    if (_noticing || !mounted) return;
    _noticing = true;
    try {
      await showTranslateNotice(context, lang: _lang);
    } finally {
      _noticing = false;
    }
  }

  /// Starts or ends the translation as the switch says; it can be turned at
  /// any time, here or in Settings. It is on from the start, but begins only
  /// once the notice has been read.
  void _syncTranslator() {
    final live = _live;
    final s = Settings.instance;
    final on =
        live != null &&
        !_stopping &&
        legalAccepted(s) &&
        s.liveTranslate &&
        TranslateEngine.instance.available;
    if (on && !s.translateNoticeSeen) {
      // Turned on just now, the switch shows the notice itself.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!s.translateNoticeSeen && s.liveTranslate && _onTop) {
          unawaited(_firstNotice());
        }
      });
      return;
    }
    if (on == (_translator != null)) return;
    if (on) {
      final project = _meeting == null
          ? null
          : ProjectStore.instance.tree.projectOf(_meeting!.id);
      _translator = LiveTranslator(
        live,
        spoken: () => translateSpoken(_lang),
        reader: () => translateReader(s),
        other: () => translateOther(s),
        terms: () => pairsFor(project),
        names: _names,
      )..addListener(_onTranslated);
    } else {
      _translator?.close();
      _translator = null;
    }
    // The service that hears is the one that translates: told anew.
    if (TranslateEngine.instance.streams && live?.provider == 'soniox') {
      if (!_stopping) live?.renew(keepDevice: true);
    }
    if (mounted) setState(() {});
  }

  void _onTranslated() {
    if (mounted) setState(() {});
  }

  /// A term of [line] was translated wrongly: corrected from now on, and in
  /// the lines already there.
  Future<void> _fixTerm(Segment line) async {
    final tr = _translator;
    final from = line.lang;
    final to = tr?.targetOf(line);
    if (tr == null || from == null || to == null) return;
    final pair = await fixTerm(
      context,
      text: line.text,
      from: from,
      to: to,
      suggest: (w) => TranslateEngine.instance.translate(w, from, to),
      project: ProjectStore.instance.tree.projectOf(_meeting?.id ?? ''),
    );
    if (pair == null) return;
    _translator?.again(word: pair[from]);
    // What is said from now on is translated with it too.
    if (TranslateEngine.instance.streams) _live?.renew(keepDevice: true);
  }

  Future<void> _translateSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: TranslateSettings(
        lang: _lang,
        project: ProjectStore.instance.tree.projectOf(_meeting?.id ?? ''),
      ),
    ),
  );

  /// Above the translated text: whose translation it is, and the way to its
  /// settings.
  Widget _translateStrip() {
    final text = Theme.of(context).textTheme;
    final split = Settings.instance.liveSplit;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 20),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // One above the other, the badge stands between the halves,
                  // right over the translations.
                  if (split == 'rows')
                    Text(t('rec_said'), style: text.titleSmall)
                  else ...[
                    TranslateCredit(
                      byDeviceToo: _translator?.usedDevice ?? false,
                    ),
                    Text(t('translate_machine'), style: text.bodySmall),
                  ],
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('rec_split'),
              tooltip: t(switch (split) {
                'columns' => 'rec_split_rows',
                'rows' => 'rec_split_off',
                _ => 'rec_split_columns',
              }),
              // What a tap gives.
              icon: switch (split) {
                'columns' => const Icon(Icons.splitscreen),
                'rows' => const Icon(Icons.crop_portrait),
                _ => const RotatedBox(
                  quarterTurns: 1,
                  child: Icon(Icons.splitscreen),
                ),
              },
              onPressed: () =>
                  Settings.instance.set('liveSplit', switch (split) {
                    'columns' => 'rows',
                    'rows' => 'off',
                    _ => 'columns',
                  }),
            ),
            IconButton(
              key: const ValueKey('translate_settings'),
              tooltip: t('settings'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: _translateSheet,
            ),
          ],
        ),
      ),
    );
  }

  /// Between the halves when they lie one above the other.
  Widget _translateDivider() => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(
        spacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TranslateCredit(byDeviceToo: _translator?.usedDevice ?? false),
          Text(
            t('translate_machine'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );

  /// What was said over its translation, each scrolling by itself. [below]
  /// holds the buttons as well: while they show, the halves share what is
  /// left, so the translation is not hidden behind them.
  Widget _stacked(
    LiveTranscriber live,
    LiveTranslator? tr,
    Widget below,
    double controlsHeight,
  ) => LayoutBuilder(
    builder: (context, area) {
      final taken = _controlsShown ? controlsHeight : 0;
      return Column(
        children: [
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            height: math.max(0, (area.maxHeight - taken - 40) / 2),
            child: LiveTranscriptView(
              live: live,
              show: LiveShow.said,
              translator: tr,
              still: _paused || _stopping,
            ),
          ),
          _translateDivider(),
          Expanded(child: below),
        ],
      );
    },
  );

  /// Fills the empty half of a split screen: what is missing and what to tap,
  /// or that translations will come here. Null once there is something else
  /// to see: a translation, or lines saying themselves what they wait for.
  Widget? _translateGuide(LiveTranscriber live, String split) {
    if (split == 'off' || _anyTranslated(live)) return null;
    if (translateGap(_lang) != null) {
      return _translateCard(narrow: split == 'columns');
    }
    if (live.lines.isNotEmpty) return null;
    return Text(
      t('translate_here'),
      key: const ValueKey('translate_here'),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium,
    );
  }

  bool _anyTranslated(LiveTranscriber live) =>
      live.interimTranslation.isNotEmpty ||
      live.lines.any((l) => l.translation != null);

  Widget _translateCard({bool narrow = false}) => TranslatePackCard(
    key: ValueKey(_lang),
    lang: _lang,
    full: true,
    narrow: narrow,
    onOff: () => Settings.instance.setBool('liveTranslate', false),
  );

  /// Settings changed: the split is one of them.
  void _onSettings() {
    _syncTranslator();
    if (mounted) setState(() {});
  }

  void _onLive() {
    final live = _live;
    if (live == null || !mounted) return;
    // Warn in the notification when live transcription drops: the screen
    // is often off during a meeting. Recording itself goes on.
    final mode = live.onDevice
        ? (live.refused != null ? 'ended' : 'device')
        : live.connected || !live.failing
        ? 'online'
        : 'offline';
    if (mode != _liveMode && !_alerting) {
      final before = _liveMode;
      _liveMode = mode;
      final p = liveLabel(live.provider);
      final text = switch (mode) {
        'ended' => _endedText(live),
        'device' => t('live_on_device').replaceAll('{p}', p),
        'offline' => t('live_offline'),
        _ => t('live_notif_text'),
      };
      _rec.notify(title: t('recording'), text: text);
      // Who transcribes changed: said wherever the user is in the app, also
      // when the recording screen is hidden. No sound: people are talking.
      if (live.onDevice) {
        _say(text, seconds: 8);
      } else if (mode == 'online' && before == 'device') {
        _say(t('live_back_online').replaceAll('{p}', p), seconds: 8);
      }
    }
    setState(() {});
  }

  /// Why the service does not hear this meeting (any longer).
  String _endedText(LiveTranscriber live) =>
      (live.refused ?? '').contains('other_device')
      ? t('live_other_device')
      : t('live_plan_ended');

  void _onOver(int minutes) {
    if (_overSaid || !mounted) return;
    _overSaid = true;
    final text = t('live_minutes_over').replaceAll('{n}', '$minutes');
    if (!_alerting) _rec.notify(title: t('recording'), text: text);
    _say(text, seconds: 8);
  }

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
      // The service charges for as long as it is connected.
      if (isPlayEdition) {
        _rest = Timer(const Duration(seconds: 30), () => _live?.rest());
      }
    }
    setState(() => _paused = !_paused);
    if (!_paused) _rest?.cancel();
    RecordingHost.instance.paused.value = _paused;
  }

  /// Switches the spoken language from now on: kept on the meeting with
  /// the time, and live transcription starts a new session in it.
  Future<void> _switchLang(String lang) async {
    final m = _meeting;
    if (lang == _lang || _stopping) return;
    setState(() => _lang = lang);
    _setup?.meetingLang = lang;
    unawaited(Settings.instance.setQuickLang(lang));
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

  /// Ticks the languages for the rest of the recording. They change once,
  /// when the board closes: each change starts a new live session, which
  /// must not happen at every tick.
  Future<void> _pickLang() async {
    var lang = _lang;
    await showLangBoard(context, current: lang, onChanged: (v) => lang = v);
    if (mounted) await _switchLang(lang);
  }

  Widget _langButton() =>
      LangBoardButton(current: _lang, onPressed: _stopping ? null : _pickLang);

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
    _translator?.removeListener(_onTranslated);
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
        await _translator?.settle();
        m.segments = List.of(live.lines);
        m.translatedOnPc = TranslateEngine.instance.onThisPc;
        m.translatedByAi = TranslateEngine.instance.byAi;
        m.translatedLive =
            live.translates ||
            (live.deviceSpans.isNotEmpty && TranslateEngine.instance.streams);
        m.translatedOffline = _translator?.usedDevice ?? false;
        m.deviceSpans = live.deviceSpans;
        m.liveGaps = List.of(live.gaps);
        m.livePending = true;
        _translator?.close();
        _translator = null;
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
            child: Text(t('discard_keep')),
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
    _translator?.close();
    _translator = null;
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
          ..deviceSpans = live.deviceSpans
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
    await (_starting = _start());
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
        return t(isAndroid ? 'quiet_both_android' : 'quiet_both');
      case SoundSource.system:
        if (!_quiet.systemQuiet) return null;
        return t(isAndroid ? 'quiet_system_android' : 'quiet_system_win');
    }
  }

  @override
  void dispose() {
    _detailsHide?.cancel();
    _lister.dispose();
    _ticker?.cancel();
    _micPoll?.cancel();
    _storageTimer?.cancel();
    _ampSub?.cancel();
    _notes?.close();
    _live?.removeListener(_onLive);
    Settings.instance.removeListener(_onSettings);
    TranslatePacks.instance.removeListener(_onTranslated);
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
      _translator?.close();
      _live?.cancel();
      // Still opening the microphone: it is closed first (see [_undoStart]).
      final starting = _meeting == null ? _starting : null;
      if (starting == null) {
        _rec.dispose();
      } else {
        starting.whenComplete(_rec.dispose);
      }
    }
    super.dispose();
  }

  /// The sound level, as bars at most [height] high.
  Widget _levelBars(double height) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: _levels
            .map(
              (v) => Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  height: math.max(3, v * (height)),
                  decoration: BoxDecoration(
                    color: _paused ? scheme.outline : scheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  /// Which kind of meeting this is; a tap changes it.
  Widget _typeChip(Meeting m) => ActionChip(
    avatar: const Icon(Icons.article_outlined, size: 18),
    label: Text(t('type_${m.meetingType ?? Settings.instance.meetingType}')),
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
          .catchError((Object e) => debugPrint('save failed: $e'));
    },
  );

  /// What the user has to know now, whatever part of the screen is folded
  /// away: nothing is heard, the microphone is gone, storage runs out.
  Widget? _notice() {
    final scheme = Theme.of(context).colorScheme;
    if (_quietHint() case final hint?) {
      return Container(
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
                Icon(Icons.hearing_disabled, color: scheme.onTertiaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    hint,
                    style: TextStyle(color: scheme.onTertiaryContainer),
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
      );
    }
    if (_alerting) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.mic_off, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _micLostText(),
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                  if (isAndroid && !isPlayEdition && _silence.reason == 'call')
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
      );
    }
    if (!_paused && _micMuted) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.mic_off, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              t('mic_muted_ok'),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      );
    }
    if (isAndroid &&
        !_paused &&
        _source.usesMic &&
        _micHint.inCall &&
        _micHint.callHelper &&
        !_micHint.speaker) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.volume_up, color: scheme.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                t('call_speaker_hint'),
                style: TextStyle(color: scheme.onTertiaryContainer),
              ),
            ),
          ],
        ),
      );
    }
    if (_minutesLeft != null && _minutesLeft! < warnMinutes) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.sd_card_alert, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                t('storage_low').replaceAll('{min}', '$_minutesLeft'),
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      );
    }
    return null;
  }

  Widget? _deviceNotice() => switch ((_deviceOff, _meeting)) {
    (final off?, final m?) => _DeviceSoundOff(
      text: t(off),
      onAdd: _paused || _stopping || _deviceAsking
          ? null
          : () => _addDeviceSound(m),
    ),
    _ => null,
  };

  Widget _sourceLine() => Text(
    '${t('sound_source')}: ${t('source_${_source.name}')}',
    style: Theme.of(context).textTheme.labelMedium,
  );

  /// On a phone the name of the stop button stands below it, in the same
  /// third of the width ([_stopLabel]).
  Widget _buttons(bool wide) {
    final buttons = [
      IconButton.outlined(
        iconSize: 32,
        tooltip: t('discard'),
        onPressed: _meeting == null ? null : _discard,
        icon: const Icon(Icons.delete_outline),
      ),
      if (wide) Flexible(child: _langButton()),
      IconButton.filled(
        iconSize: 48,
        tooltip: _paused ? t('resume') : t('pause'),
        onPressed: _meeting == null ? null : _togglePause,
        icon: Icon(_paused ? Icons.mic : Icons.pause),
      ),
      if (wide)
        // Room for the name on the button itself.
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
          onPressed: _meeting == null || _stopping ? null : _stop,
          icon: const Icon(Icons.stop, size: 28),
          label: Text(t('stop_and_process')),
        )
      else
        IconButton.filledTonal(
          iconSize: 32,
          tooltip: t('stop_and_process'),
          onPressed: _meeting == null || _stopping ? null : _stop,
          icon: const Icon(Icons.stop),
        ),
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: wide
          ? buttons
          : [for (final b in buttons) Expanded(child: Center(child: b))],
    );
  }

  Widget _stopLabel() => Row(
    children: [
      const Spacer(flex: 2),
      Expanded(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              t('stop_and_process'),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        ),
      ),
    ],
  );

  /// Without live text: the clock and messages centred (they scroll when the
  /// window is too low), the buttons always in sight below.
  Widget _plainBody(bool wide) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    fmtTime(_watch.elapsed.inSeconds),
                    style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _levelBars(80),
                  const SizedBox(height: 8),
                  _deviceNotice() ?? _sourceLine(),
                  if (_meeting != null && _source.usesMic) _micChip(),
                  if (_meeting case final m?) _typeChip(m),
                  const SizedBox(height: 8),
                  _notice() ??
                      (_liveOff != null
                          ? _LiveOffCard(reason: _liveOff!, lang: _lang)
                          : Text(
                              t('keep_screen'),
                              style: Theme.of(context).textTheme.bodySmall,
                            )),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // On a phone the languages need a row of their own.
        if (!wide) ...[_langButton(), const SizedBox(height: 12)],
        _buttons(wide),
        if (!wide) ...[
          const SizedBox(height: 8),
          _stopLabel(),
          const SizedBox(height: 24),
        ],
      ],
    ),
  );

  /// With live text: the text over the whole screen. Only what needs the
  /// user's attention stays above it; the rest opens from the button in the
  /// title bar ([_detailsPanel]).
  Widget _liveBody(LiveTranscriber live, bool wide) {
    final scheme = Theme.of(context).colorScheme;
    final down = !live.connected && live.failing;
    final tr = _translator;
    // Without translations there is nothing to put in the other half.
    final split = tr == null ? 'off' : Settings.instance.liveSplit;
    final guide = tr == null ? null : _translateGuide(live, split);
    final notices = [
      ?_notice(),
      ?_deviceNotice(),
      if (_startedOut && !live.onDevice)
        Row(
          key: const ValueKey('live_start_device'),
          children: [
            Icon(Icons.smartphone, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(t('live_start_device'))),
          ],
        ),
      if (live.onDevice)
        Row(
          key: const ValueKey('live_on_device'),
          children: [
            Icon(Icons.smartphone, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                live.refused != null
                    ? _endedText(live)
                    : t('live_on_device')
                          .replaceAll('{p}', liveLabel(live.provider)),
              ),
            ),
          ],
        )
      else if (down || live.reconnecting)
        Row(
          children: [
            Icon(
              down ? Icons.cloud_off : Icons.sync,
              size: 18,
              color: down ? scheme.error : scheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                t(down ? 'live_offline' : 'live_reconnecting'),
                style: TextStyle(color: down ? scheme.error : null),
              ),
            ),
          ],
        ),
    ];
    final label = MediaQuery.textScalerOf(context).scale(18);
    final controlsHeight = wide ? 88.0 : 156 + label;
    final view = LiveTranscriptView(
      // Another layout starts at the newest line.
      key: ValueKey(split),
      live: live,
      show: switch (split) {
        'columns' => LiveShow.columns,
        'rows' => LiveShow.translated,
        _ => LiveShow.both,
      },
      translator: tr,
      onFixTerm: _fixTerm,
      keepControls: _paused || _stopping,
      still: _paused || _stopping,
      controlsHeight: controlsHeight,
      guide: guide,
      onControls: (on) {
        if (mounted && _controlsShown != on) {
          setState(() => _controlsShown = on);
        }
      },
      controls: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(
          children: [
            if (!wide) ...[_langButton(), const SizedBox(height: 12)],
            SizedBox(height: 64, child: _buttons(wide)),
            if (!wide) ...[const SizedBox(height: 8), _stopLabel()],
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, area) => Column(
        children: [
          if (notices.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: area.maxHeight * .4),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(spacing: 8, children: notices),
              ),
            ),
          if (_translator != null) ...[
            _translateStrip(),
            // In a split screen it stands where the translations would be.
            if (guide == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _translateCard(),
              ),
          ],
          const SpeakersLiveNote(),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: split == 'rows'
                      ? _stacked(live, tr, view, controlsHeight)
                      : view,
                ),
                if (_details)
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 0,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: area.maxHeight * .6,
                      ),
                      child: TapRegion(
                        groupId: _detailsRegion,
                        // The touch also does what it was meant for, e.g.
                        // scroll the text or pause.
                        onTapOutside: (_) {
                          if (_onTop) _showDetails(false);
                        },
                        onTapInside: (_) => _armDetails(),
                        child: _detailsPanel(live),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showDetails(bool on) {
    _detailsHide?.cancel();
    if (_details != on) setState(() => _details = on);
    if (on) _armDetails();
  }

  /// Starts the time after which the details fold away by themselves.
  void _armDetails() {
    _detailsHide?.cancel();
    // Someone using a screen reader needs longer: nothing folds by itself.
    if (MediaQuery.of(context).accessibleNavigation) return;
    _detailsHide = Timer(LiveTranscriptView.controlsFor, () {
      if (!mounted) return;
      // Still choosing in a dialog opened from here.
      if (!_onTop) return _armDetails();
      _showDetails(false);
    });
  }

  /// Whether no dialog or sheet lies over this screen.
  bool get _onTop => ModalRoute.of(context)?.isCurrent ?? true;

  /// Sound level, source, kind of meeting, languages and draft summary.
  Widget _detailsPanel(LiveTranscriber live) {
    final text = Theme.of(context).textTheme;
    final notes = _notes;
    final on = t('live_on').replaceAll('{p}', liveLabel(live.provider));
    return Material(
      key: const ValueKey('rec_details_panel'),
      elevation: 3,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            _levelBars(40),
            if (_deviceOff == null) _sourceLine(),
            Text(
              live.quietInput ? '$on · ${t('live_quiet')}' : on,
              textAlign: TextAlign.center,
              style: text.labelMedium,
            ),
            if (_liveStandIn)
              Text(
                t('live_stand_in')
                    .replaceAll('{x}', _langName(_lang))
                    .replaceAll('{p}', liveLabel(live.provider)),
                textAlign: TextAlign.center,
                style: text.bodySmall,
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                if (_meeting case final m?) _typeChip(m),
                if (_source.usesMic) _micChip(),
                if (notes != null)
                  ActionChip(
                    avatar: notes.busy
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notes, size: 18),
                    label: Text(
                      notes.chunks.isEmpty
                          ? t('draft_summary')
                          : '${t('draft_summary')} (${notes.chunks.length})',
                    ),
                    onPressed: notes.chunks.isEmpty
                        ? null
                        : () => showDraftSummary(context, notes.chunks),
                  ),
                if (live.quietInput && _canSwitchToFar && _micSetting != 'auto')
                  ActionChip(
                    avatar: const Icon(Icons.hearing, size: 18),
                    label: Text(t('mic_far_switch')),
                    onPressed: () => _switchMic('far'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final state = Text(_paused ? t('paused') : t('recording'));
    final live = _error == null ? _live : null;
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
          titleSpacing: live == null ? null : 0,
          title: live == null
              ? state
              : Row(
                  children: [
                    Icon(
                      _paused ? Icons.pause : Icons.fiber_manual_record,
                      size: 16,
                      color: _paused
                          ? null
                          : Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      fmtTime(_watch.elapsed.inSeconds),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: DefaultTextStyle.merge(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                        child: state,
                      ),
                    ),
                  ],
                ),
          actions: [
            const UsageRing(),
            if (live != null && TranslateEngine.instance.available) ...[
              IconButton(
                key: const ValueKey('rec_translate'),
                tooltip: translateAction,
                isSelected: _translator != null,
                style: _translator == null
                    ? null
                    : IconButton.styleFrom(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .secondaryContainer,
                      ),
                icon: const Icon(Icons.translate),
                onPressed: () =>
                    setLiveTranslate(context, _translator == null, lang: _lang),
              ),
              if (_translator != null) TranslateNoticeButton(lang: _lang),
            ],
            if (live != null)
              TapRegion(
                groupId: _detailsRegion,
                child: IconButton(
                  key: const ValueKey('rec_details'),
                  tooltip: t('rec_details'),
                  isSelected: _details,
                  icon: const Icon(Icons.tune),
                  onPressed: () => _showDetails(!_details),
                ),
              ),
          ],
        ),
        body: Readable(
          child: SafeArea(
            child: _error != null
                ? _ErrorView(
                    message: _error!,
                    details: _errorDetails,
                    micDenied: _micDenied,
                    onRetry: () {
                      setState(() {
                        _error = null;
                        _errorDetails = null;
                        _micDenied = false;
                      });
                      _starting = _start();
                    },
                  )
                : live != null
                ? _liveBody(live, wide)
                : _plainBody(wide),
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
              Expanded(
                child: Text(
                  TranslateEngine.instance.available &&
                          Settings.instance.liveTranslate
                      ? '$text\n${t('translate_need_live')}'
                      : text,
                ),
              ),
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
    required this.details,
    required this.micDenied,
    required this.onRetry,
  });
  final String message;
  final String? details;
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
          if (details case final d?) ErrorDetailsButton(d),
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
