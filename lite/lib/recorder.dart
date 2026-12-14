import 'dart:async';
import 'dart:io';
import 'dart:math' as math;


import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:record/record.dart';

import 'native.dart';
import 'settings.dart';
import 'stats.dart';
import 'wav.dart';
import 'i18n.dart';

/// Foreground service entry point. The service only keeps the app alive
/// with a notification; recording and transcription run in the app.
@pragma('vm:entry-point')
void startKeepAlive() {
  FlutterForegroundTask.setTaskHandler(_Handler());
}

class _Handler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}
  @override
  void onRepeatEvent(DateTime timestamp) {}
  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

void initKeepAlive() {
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'lite_work',
      channelName: t('notif.channel'),
      channelDescription: t('notif.channel_desc'),
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: true,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true,
    ),
  );
}

/// Keeps the app alive while recording or transcribing (either may run).
class KeepAwake {
  static int _users = 0;

  static Future<void> start(String title, {bool mic = false}) async {
    _users++;
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(notificationTitle: title);
      return;
    }
    await FlutterForegroundTask.startService(
      serviceId: 811,
      serviceTypes: [
        if (mic) ForegroundServiceTypes.microphone,
        ForegroundServiceTypes.dataSync,
      ],
      notificationTitle: title,
      notificationText: 'MeetNote Lite',
      callback: startKeepAlive,
    );
  }

  static Future<void> update(String text) async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(notificationText: text);
    }
  }

  static Future<void> stop() async {
    _users = math.max(0, _users - 1);
    if (_users == 0) await FlutterForegroundTask.stopService();
  }
}

/// Records 16 kHz mono PCM into numbered .wav parts of [partSeconds] each,
/// so a meeting cut off by a crash or a killed app loses at most the last
/// few seconds, never the whole recording.
class LiteRecorder {
  LiteRecorder(this.audioDir, {this.partSeconds = 300});

  final String audioDir;
  final int partSeconds;
  final AudioRecorder _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  WavWriter? _part;
  int _partIndex = 0;
  double _doneSeconds = 0;
  bool paused = false;
  Future<void> _queue = Future.value();
  Timer? _spaceTimer;

  /// Level 0..1 of the last chunk, for the meter.
  final level = ValueNotifier<double>(0);
  final elapsed = ValueNotifier<double>(0);

  /// Set when recording stopped by itself, e.g. the phone ran out of space.
  final stoppedReason = ValueNotifier<String?>(null);

  /// Whether the sound is good enough to transcribe, for the hint on screen.
  final quality = ValueNotifier<AudioQuality>(AudioQuality.ok);
  final _check = AudioCheck();

  /// The microphone in use: null for the phone's own, else the external one.
  final mic = ValueNotifier<InputDevice?>(null);

  static const minFreeBytes = 200 * 1024 * 1024;

  Future<bool> hasPermission() => _rec.hasPermission();

  /// The external microphone recording would use now, if any. Needs the
  /// microphone permission; null without it.
  static Future<InputDevice?> externalMic() async {
    if (!Settings.preferExternalMic) return null;
    final r = AudioRecorder();
    try {
      if (!await r.hasPermission(request: false)) return null;
      return pickExternalMic(await r.listInputDevices());
    } catch (_) {
      return null;
    } finally {
      await r.dispose();
    }
  }

  Future<void> start() async {
    await Directory(audioDir).create(recursive: true);
    _partIndex = Directory(audioDir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.wav'))
        .length;
    for (final f in Directory(audioDir).listSync().whereType<File>()) {
      if (f.path.endsWith('.wav')) _doneSeconds += wavSeconds(f.path);
    }
    await _openPart();
    InputDevice? device;
    if (Settings.preferExternalMic) {
      try {
        device = pickExternalMic(await _rec.listInputDevices());
      } catch (e) {
        debugPrint('mics: $e');
      }
    }
    mic.value = device;
    final stream = await _rec.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
        device: device,
        androidConfig: const AndroidRecordConfig(
          audioSource: AndroidAudioSource.voiceRecognition,
        ),
      ),
    );
    _sub = stream.listen((chunk) {
      _queue = _queue.then((_) => _write(chunk));
    });
    _spaceTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      final free = await Native.freeBytes(audioDir);
      if (free >= 0 && free < minFreeBytes) {
        stoppedReason.value = t('record.stopped_space');
        await stop();
      }
    });
  }

  Future<void> _openPart() async {
    _partIndex++;
    final name = 'part-${_partIndex.toString().padLeft(3, '0')}.wav';
    _part = await WavWriter.open('$audioDir/$name');
  }

  Future<void> _write(Uint8List chunk) async {
    final part = _part;
    if (part == null) return;
    await part.add(chunk);
    var sum = 0.0;
    var clipped = 0;
    final d = ByteData.sublistView(chunk);
    final n = chunk.length ~/ 2;
    for (var i = 0; i < n; i++) {
      final v = d.getInt16(i * 2, Endian.little) / 32768.0;
      sum += v * v;
      if (v >= 0.99 || v <= -0.99) clipped++;
    }
    final rms = n == 0 ? 0.0 : math.sqrt(sum / n);
    level.value = math.min(1, rms * 4);
    if (!paused && n > 0) {
      final q = _check.add(rms, clipped / n, n / sampleRate);
      if (q != quality.value) {
        if (q == AudioQuality.quiet) Stats.add(StatKey.quietWarnings);
        if (q == AudioQuality.clipping) Stats.add(StatKey.clipWarnings);
      }
      quality.value = q;
    }
    elapsed.value = _doneSeconds + part.seconds;
    if (part.seconds >= partSeconds) {
      _doneSeconds += part.seconds;
      await part.close();
      await _openPart();
    }
  }

  Future<void> pause() async {
    await _rec.pause();
    paused = true;
  }

  Future<void> resume() async {
    await _rec.resume();
    paused = false;
  }

  /// Stops and closes the last part. Returns the total seconds recorded.
  Future<double> stop() async {
    _spaceTimer?.cancel();
    _spaceTimer = null;
    if (_part == null) return elapsed.value;
    await _rec.stop();
    await _sub?.cancel();
    _sub = null;
    await _queue;
    final part = _part!;
    _part = null;
    await part.close();
    if (part.dataBytes == 0) await File(part.path).delete();
    return elapsed.value;
  }

  Future<void> dispose() async {
    await stop();
    await _rec.dispose();
  }
}


enum AudioQuality { ok, quiet, clipping }

/// Judges the sound from each chunk's loudness (RMS, 0..1) and the share of
/// samples at full scale. Quiet only when nothing louder than a whisper came
/// in for a while, so ordinary pauses between speakers don't count.
class AudioCheck {
  /// Below this RMS (about -40 dBFS) speech is hard to transcribe.
  static const quietRms = 0.01;
  static const quietSeconds = 8.0;

  /// More than this share of samples at full scale means distortion.
  static const clipShare = 0.002;
  static const clipHoldSeconds = 3.0;

  double _t = 0;
  double _lastLoud = 0;
  double _lastClip = -100;

  AudioQuality add(double rms, double clippedShare, double seconds) {
    _t += seconds;
    if (rms >= quietRms) _lastLoud = _t;
    if (clippedShare > clipShare) _lastClip = _t;
    if (_t - _lastClip < clipHoldSeconds) return AudioQuality.clipping;
    if (_t - _lastLoud >= quietSeconds) return AudioQuality.quiet;
    return AudioQuality.ok;
  }
}

/// The external microphone to prefer: wired or USB first, then Bluetooth.
/// Null when only the phone's own microphone is there.
InputDevice? pickExternalMic(List<InputDevice> devices) {
  const order = [
    InputDeviceType.wiredHeadset,
    InputDeviceType.usb,
    InputDeviceType.lineIn,
    InputDeviceType.bluetoothSco,
    InputDeviceType.bluetoothLe,
  ];
  for (final type in order) {
    for (final d in devices) {
      if (d.type == type) return d;
    }
  }
  return null;
}
