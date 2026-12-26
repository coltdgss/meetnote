import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../l10n.dart';
import '../platform.dart';
import 'notify.dart';
import 'recorder.dart';

/// What the notification service can do. Swapped for a fake in tests.
abstract class ServiceBackend {
  Future<bool> running();
  Future<void> start({
    required bool microphone,
    required String title,
    required String text,
  });
  Future<void> update({required String title, required String text});
  Future<void> stop();
}

class ForegroundBackend implements ServiceBackend {
  @override
  Future<bool> running() => FlutterForegroundTask.isRunningService;

  @override
  Future<void> start({
    required bool microphone,
    required String title,
    required String text,
  }) async {
    // Android shows the channel's name in its settings: use the language the
    // app has now. The plugin names a new channel only, so one made earlier
    // is renamed.
    initForegroundService();
    await Notify.nameChannel(
      recordingChannel,
      t('notif_channel_rec'),
      t('notif_channel_rec_desc'),
    );
    final r = await FlutterForegroundTask.startService(
      serviceId: 701,
      // One type only. Android 15 limits dataSync services to 6 hours a
      // day and then stops the whole service: a recording must not carry
      // that type, or a long day of meetings could end one half-way.
      serviceTypes: [
        microphone
            ? ForegroundServiceTypes.microphone
            : ForegroundServiceTypes.dataSync,
      ],
      notificationTitle: title,
      notificationText: text,
      callback: startRecordingService,
    );
    if (r is ServiceRequestFailure) debugPrint('keepalive: start ${r.error}');
  }

  @override
  Future<void> update({required String title, required String text}) async {
    await FlutterForegroundTask.updateService(
      notificationTitle: title,
      notificationText: text,
    );
  }

  @override
  Future<void> stop() async {
    await FlutterForegroundTask.stopService();
  }
}

/// Computers keep running while minimised, so there is nothing to start.
class NoServiceBackend implements ServiceBackend {
  @override
  Future<bool> running() async => false;

  @override
  Future<void> start({
    required bool microphone,
    required String title,
    required String text,
  }) async {}

  @override
  Future<void> update({required String title, required String text}) async {}

  @override
  Future<void> stop() async {}
}

/// One notification service shared by recording and processing, so Android
/// (and Samsung's app sleeping) keeps the app alive while either is running.
/// The service stops only when neither needs it any more.
class KeepAlive {
  KeepAlive(this._backend);

  static KeepAlive instance = KeepAlive(
    isAndroid ? ForegroundBackend() : NoServiceBackend(),
  );

  final ServiceBackend _backend;
  bool _recording = false;
  bool _micType = false;
  int _processing = 0;
  String _procTitle = '';
  String _procText = '';
  Future<void> _queue = Future.value();

  bool get recording => _recording;
  int get processing => _processing;

  /// Runs service calls one after another; a failing call never breaks the
  /// recording or the processing it protects.
  Future<void> _run(Future<void> Function() f) {
    final next = _queue.then((_) async {
      try {
        await f();
      } catch (e) {
        debugPrint('keepalive: $e');
      }
    });
    _queue = next;
    return next;
  }

  Future<void> startRecording({required String title, required String text}) {
    _recording = true;
    return _run(() async {
      // A service started for processing has no microphone type: restart it.
      if (await _backend.running()) {
        if (_micType) {
          await _backend.update(title: title, text: text);
          return;
        }
        await _backend.stop();
      }
      await _backend.start(microphone: true, title: title, text: text);
      _micType = true;
    });
  }

  Future<void> stopRecording() {
    _recording = false;
    return _run(() async {
      if (_processing > 0) {
        await _backend.update(title: _procTitle, text: _procText);
      } else {
        await _backend.stop();
        _micType = false;
      }
    });
  }

  Future<void> beginProcessing({required String title, required String text}) {
    _processing++;
    _procTitle = title;
    _procText = text;
    return _run(() async {
      if (_recording) return;
      if (await _backend.running()) {
        await _backend.update(title: title, text: text);
      } else {
        await _backend.start(microphone: false, title: title, text: text);
        _micType = false;
      }
    });
  }

  /// Changes the processing notification, e.g. to name the current step.
  Future<void> updateProcessing({required String title, required String text}) {
    if (_processing == 0) return Future.value();
    _procTitle = title;
    _procText = text;
    return _run(() async {
      if (_recording) return;
      if (await _backend.running()) {
        await _backend.update(title: title, text: text);
      }
    });
  }

  Future<void> endProcessing() {
    if (_processing > 0) _processing--;
    return _run(() async {
      if (_processing == 0 && !_recording) {
        await _backend.stop();
        _micType = false;
      }
    });
  }
}
