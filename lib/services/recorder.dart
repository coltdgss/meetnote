import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:record/record.dart';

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
      channelName: 'Recording',
      channelDescription: 'Shown while a meeting is being recorded',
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
    if (await FlutterForegroundTask.checkNotificationPermission() !=
        NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    return mic;
  }

  Future<void> start(String path,
      {required String title, required String text}) async {
    await FlutterForegroundTask.startService(
      serviceId: 701,
      serviceTypes: const [ForegroundServiceTypes.microphone],
      notificationTitle: title,
      notificationText: text,
      callback: startRecordingService,
    );
    // AAC mono 16 kHz at 48 kbps: about 21 MB per hour, good for speech.
    await _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 16000,
        bitRate: 48000,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: path,
    );
  }

  Future<void> pause() => _rec.pause();
  Future<void> resume() => _rec.resume();

  Stream<Amplitude> amplitude() =>
      _rec.onAmplitudeChanged(const Duration(milliseconds: 200));

  Future<String?> stop() async {
    final p = await _rec.stop();
    await FlutterForegroundTask.stopService();
    return p;
  }

  Future<void> cancel() async {
    await _rec.cancel();
    await FlutterForegroundTask.stopService();
  }

  Future<void> dispose() => _rec.dispose();
}
