import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:record/record.dart';

import '../platform.dart';
import 'keep_alive.dart';

/// Foreground service entry point. The service only keeps the app process
/// alive with a notification while recording; recording itself runs in the app.
@pragma('vm:entry-point')
void startRecordingService() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

void initForegroundService() {
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'recording',
      channelName: 'Recording & processing',
      channelDescription:
          'Shown while a meeting is being recorded or processed',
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

class MeetingRecorder {
  final AudioRecorder _rec = AudioRecorder();

  Future<bool> ensurePermissions() async {
    final mic = await _rec.hasPermission();
    if (!isAndroid) return mic;
    if (await FlutterForegroundTask.checkNotificationPermission() !=
        NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    return mic;
  }

  /// Ogg Opus keeps everything written so far playable if the phone kills the
  /// app mid-meeting; an unfinished .m4a cannot be opened. Falls back to AAC.
  Future<String> fileExtension() async =>
      await _rec.isEncoderSupported(AudioEncoder.opus) ? 'ogg' : 'm4a';

  /// Builds the recorder settings from the user's microphone choices.
  static RecordConfig configFor({
    required String extension,
    required String micMode,
    required String quality,
    required bool bluetooth,
  }) {
    final high = quality == 'high';
    final opus = extension == 'ogg';
    final room = micMode == 'room';
    // Windows records AAC with its own encoder, which only takes 44.1 or
    // 48 kHz at 96 kbit/s or more.
    final winAac = !opus && Platform.isWindows;
    return RecordConfig(
      encoder: opus ? AudioEncoder.opus : AudioEncoder.aacLc,
      sampleRate: high || winAac ? 48000 : 16000,
      bitRate: winAac
          ? (high ? 160000 : 96000)
          : opus
          ? (high ? 64000 : 32000)
          : (high ? 128000 : 48000),
      numChannels: 1,
      // Room: far-field voice-recognition input with gain control, so people
      // across the table are not filtered out. Near: phone-call style cleanup.
      autoGain: true,
      echoCancel: !room,
      noiseSuppress: !room,
      androidConfig: AndroidRecordConfig(
        audioSource: room
            ? AndroidAudioSource.voiceRecognition
            : AndroidAudioSource.mic,
        manageBluetooth: bluetooth,
      ),
    );
  }

  Future<void> start(
    String path, {
    required RecordConfig config,
    required String title,
    required String text,
  }) async {
    debugPrint('recorder: starting foreground service');
    await KeepAlive.instance.startRecording(title: title, text: text);
    debugPrint('recorder: starting microphone ($path)');
    await _rec.start(config, path: path);
    debugPrint('recorder: started');
  }

  Future<void> pause() => _rec.pause();
  Future<void> resume() => _rec.resume();

  Stream<Amplitude> amplitude() =>
      _rec.onAmplitudeChanged(const Duration(milliseconds: 200));

  Future<String?> stop() async {
    try {
      return await _rec.stop();
    } finally {
      await KeepAlive.instance.stopRecording();
    }
  }

  Future<void> cancel() async {
    try {
      await _rec.cancel();
    } finally {
      await KeepAlive.instance.stopRecording();
    }
  }

  Future<void> dispose() => _rec.dispose();
}

/// Battery optimisation: Android and phone makers' "sleeping apps" can stop a
/// long recording when the screen is off.
class BatteryHelper {
  /// Always true on a computer, which has no such setting.
  static Future<bool> isUnrestricted() async =>
      !isAndroid || await FlutterForegroundTask.isIgnoringBatteryOptimizations;

  static Future<bool> requestUnrestricted() async =>
      !isAndroid ||
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();

  static Future<bool> openSettings() async =>
      isAndroid &&
      await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
}
