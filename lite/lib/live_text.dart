import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'audio_setup.dart';
import 'models.dart';
import 'packs.dart';
import 'script_filter.dart';
import 'settings.dart';
import 'stats.dart';
import 'transcriber.dart';
import 'wav.dart';
import 'words.dart';

/// One line shown while recording. The real transcript is still made after
/// the meeting, from the whole recording; these lines are only a preview.
class LiveLine {
  const LiveLine(this.start, this.text, this.lang);
  final double start;
  final String text;
  final String lang;
}

enum LiveState {
  /// Off in settings, or not started.
  off,
  on,

  /// No pack for the language being spoken now.
  noPack,

  /// Stopped because the phone could not keep up, so the recording is not
  /// put at risk.
  tooSlow,

  /// Stopped because the recording had a gap while it ran.
  stoppedForRecording,
  failed,
}

/// The app's own engine for showing [lang] while recording: the small
/// Vietnamese pack, else Dolphin. Qwen is too heavy to run beside a
/// recording, and the phone's own recogniser can't share the microphone.
Engine? liveEngineFor(String lang) {
  if (lang == 'vi' && Packs.installed(packVi)) return Engine.vi;
  if (dolphinLangs.contains(lang) && Packs.installed(packDolphin)) {
    return Engine.dolphin;
  }
  return null;
}

/// Whether live text starts on by itself on this phone: not on weak ones.
bool liveTextDefault(DeviceTier tier) => tier != DeviceTier.low;

/// Reads the recording's files as they grow and writes what is said on a
/// separate isolate, one thread, so the recorder is never waited on. The
/// files are only read; nothing here touches the recording.
class LiveCaptions {
  LiveCaptions(this.meeting, this.audioDir, {this.gapCount});

  final Meeting meeting;
  final String audioDir;

  /// The recorder's gap counter: a new gap while live text runs stops it.
  final ValueListenable<int>? gapCount;

  final lines = ValueNotifier<List<LiveLine>>(const []);
  final state = ValueNotifier<LiveState>(LiveState.off);

  /// Seconds of sound sent but not yet written out.
  @visibleForTesting
  double get backlog => _sent - _done;

  /// More than this behind, and live text stops.
  static const maxBacklogSeconds = 25.0;

  Isolate? _iso;
  SendPort? _toWorker;
  ReceivePort? _rx;
  Timer? _timer;
  int _gapsAtStart = 0;
  double _sent = 0;
  double _done = 0;
  String? _file;
  int _offset = 44;
  late final List<Engine> _engines;
  late final WordList _words;
  bool _reading = false;

  Future<void> start() async {
    if (_iso != null) return;
    _engines = [
      for (final e in [Engine.vi, Engine.dolphin])
        if (Packs.installed(packOf(e)!)) e,
    ];
    _words = Words.forMeeting(meeting);
    _gapsAtStart = gapCount?.value ?? 0;
    gapCount?.addListener(_onGap);
    try {
      final rx = ReceivePort();
      _rx = rx;
      _iso = await Isolate.spawn(_liveWorker, [
        rx.sendPort,
        await Packs.vadModel(),
        [
          for (final e in _engines) [e.name, Packs.path(packOf(e)!)],
        ],
      ]);
      rx.listen(_onWorker);
      state.value = _stateFor(meeting.language);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _pump());
    } catch (e) {
      debugPrint('live: $e');
      state.value = LiveState.failed;
      await stop();
    }
  }

  LiveState _stateFor(String lang) {
    final e = liveEngineFor(lang);
    return e != null && _engines.contains(e) ? LiveState.on : LiveState.noPack;
  }

  void _onGap() {
    if ((gapCount?.value ?? 0) > _gapsAtStart && _iso != null) {
      Stats.add(StatKey.liveStopped, kind: 'live.gap');
      _end(LiveState.stoppedForRecording);
    }
  }

  void _onWorker(dynamic msg) {
    if (msg is SendPort) {
      _toWorker = msg;
      return;
    }
    if (msg is String) {
      debugPrint('live: $msg');
      _end(LiveState.failed);
      return;
    }
    final m = msg as List;
    final start = (m[0] as num).toDouble();
    final end = (m[1] as num).toDouble();
    if (end > _done) _done = end;
    if (m.length < 3) return; // progress only
    final lang = meeting.languageAt(start);
    var text = (m[2] as String).trim();
    if (_engines[m[3] as int] == Engine.vi) text = capFirst(text.toLowerCase());
    text = applyWords(dropForeignScripts(text, lang), _words);
    if (text.isEmpty) return;
    lines.value = [...lines.value, LiveLine(start, text, lang)];
  }

  /// The part being written now: the last one by name.
  String? _currentPart() {
    final d = Directory(audioDir);
    if (!d.existsSync()) return null;
    final parts = d
        .listSync()
        .whereType<File>()
        .map((f) => f.path)
        .where((p) => p.endsWith('.wav'))
        .toList()
      ..sort();
    return parts.isEmpty ? null : parts.last;
  }

  Future<void> _pump() async {
    final to = _toWorker;
    if (to == null || _reading || _iso == null) return;
    _reading = true;
    try {
      if (backlog > maxBacklogSeconds) {
        await Stats.add(StatKey.liveStopped, kind: 'live.slow');
        _end(LiveState.tooSlow);
        return;
      }
      final part = _currentPart();
      if (part == null) return;
      if (_file != part) {
        // A new part: finish the old one first, then start after its header.
        if (_file != null) _send(to, _readNew(_file!));
        _file = part;
        _offset = 44;
      }
      _send(to, _readNew(part));
    } finally {
      _reading = false;
    }
  }

  Uint8List _readNew(String path) {
    final f = File(path);
    if (!f.existsSync()) return Uint8List(0);
    final raf = f.openSync();
    try {
      final len = raf.lengthSync();
      final n = (len - _offset) & ~1;
      if (n <= 0) return Uint8List(0);
      raf.setPositionSync(_offset);
      final b = raf.readSync(n);
      _offset += b.length & ~1;
      return b;
    } finally {
      raf.closeSync();
    }
  }

  void _send(SendPort to, Uint8List pcm) {
    if (pcm.isEmpty) return;
    final secs = pcm.length / 2 / sampleRate;
    final lang = meeting.languageAt(_sent);
    final e = liveEngineFor(lang);
    final idx = e == null ? -1 : _engines.indexOf(e);
    state.value = idx < 0 ? LiveState.noPack : LiveState.on;
    to.send([TransferableTypedData.fromList([pcm]), _sent, idx]);
    _sent += secs;
  }

  void _end(LiveState s) {
    state.value = s;
    _stopWorker();
  }

  void _stopWorker() {
    _timer?.cancel();
    _timer = null;
    gapCount?.removeListener(_onGap);
    _toWorker?.send(null);
    _toWorker = null;
    final iso = _iso;
    _iso = null;
    // Give the worker a moment to free its models, then make sure it ends.
    if (iso != null) {
      Future<void>.delayed(const Duration(seconds: 3), () {
        iso.kill(priority: Isolate.immediate);
      });
    }
    _rx?.close();
    _rx = null;
  }

  Future<void> stop() async {
    if (state.value == LiveState.on || state.value == LiveState.noPack) {
      state.value = LiveState.off;
    }
    _stopWorker();
  }

  /// Whether live text is turned on for this phone.
  static bool get enabled =>
      Settings.liveText ?? liveTextDefault(DeviceAudio.current.tier);
}

/// Runs on its own isolate with one thread. Gets [pcm16, start seconds,
/// engine index or -1] and sends [start, end] for each chunk it has
/// listened to, and [start, end, text, engine index] for each piece of
/// speech the VAD closes.
Future<void> _liveWorker(List<Object> args) async {
  final out = args[0] as SendPort;
  final vadPath = args[1] as String;
  final engines = [for (final e in args[2] as List) (e as List).cast<String>()];
  final rx = ReceivePort();
  out.send(rx.sendPort);
  late final sherpa.VoiceActivityDetector vad;
  try {
    sherpa.initBindings();
    vad = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: vadPath,
          minSilenceDuration: 0.4,
          minSpeechDuration: 0.25,
          // Short pieces, so words show soon after they are said.
          maxSpeechDuration: 8,
        ),
        numThreads: 1,
        debug: false,
      ),
      bufferSizeInSeconds: 30,
    );
  } catch (e) {
    out.send('model: $e');
    return;
  }
  sherpa.OfflineRecognizer? rec;
  var loaded = -1;
  // Which engine each stretch of the stream uses: [sample, index, ...].
  final marks = <int>[];
  var fed = 0; // samples given to the VAD
  final pending = <double>[];

  int engineAt(int sample) {
    var idx = -1;
    for (var i = 0; i + 1 < marks.length; i += 2) {
      if (marks[i] <= sample) idx = marks[i + 1];
    }
    return idx;
  }

  void drain(double origin) {
    while (!vad.isEmpty()) {
      final seg = vad.front();
      final idx = engineAt(seg.start);
      final start = origin + seg.start / sampleRate;
      final end = start + seg.samples.length / sampleRate;
      if (idx >= 0) {
        if (idx != loaded) {
          rec?.free();
          rec = makeRecognizer(engines[idx][0], engines[idx][1], const [], 1);
          loaded = idx;
        }
        final r = rec;
        if (r != null) {
          final s = r.createStream();
          s.acceptWaveform(samples: seg.samples, sampleRate: sampleRate);
          r.decode(s);
          out.send([start, end, r.getResult(s).text, idx]);
          s.free();
        }
      }
      vad.pop();
    }
  }

  double? origin;
  await for (final msg in rx) {
    if (msg == null) break;
    try {
      final job = msg as List;
      final bytes = (job[0] as TransferableTypedData).materialize().asUint8List();
      final start = (job[1] as num).toDouble();
      final idx = job[2] as int;
      origin ??= start;
      final d = ByteData.sublistView(bytes);
      if (marks.length < 2 || marks.last != idx) marks.addAll([fed + pending.length, idx]);
      for (var i = 0; i + 1 < bytes.length; i += 2) {
        pending.add(d.getInt16(i, Endian.little) / 32768.0);
      }
      const win = 512;
      var i = 0;
      for (; i + win <= pending.length; i += win) {
        vad.acceptWaveform(Float32List.fromList(pending.sublist(i, i + win)));
        drain(origin);
      }
      pending.removeRange(0, i);
      fed += i;
      out.send([start, start + bytes.length / 2 / sampleRate]);
    } catch (e) {
      out.send('$e');
      break;
    }
  }
  rec?.free();
  vad.free();
}
