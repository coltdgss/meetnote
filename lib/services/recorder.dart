import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:record/record.dart';

import '../edition.dart';
import '../l10n.dart';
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
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Android brought the service back after the app's process had been
    // ended: no recording or processing runs in this new process, so a
    // "Recording" notification would be a lie. Close it.
    if (starter == TaskStarter.system) {
      await FlutterForegroundTask.stopService();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// The Android notification channel of recording and processing.
const recordingChannel = 'recording';

void initForegroundService() {
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: recordingChannel,
      channelName: t('notif_channel_rec'),
      channelDescription: t('notif_channel_rec_desc'),
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: true,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWakeLock: true,
      // Keeps Wi-Fi at full speed with the screen off, so live
      // transcription of a long meeting is not cut off by Wi-Fi sleep.
      allowWifiLock: true,
      // Swiping the app away from Recents must not end a meeting being
      // recorded: the app's engine is kept (MainActivity), and this service
      // keeps the process. Matches android:stopWithTask="false".
      stopWithTask: false,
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

  /// Set before recording when the "record during calls" helper is on.
  /// Android then lets this app keep the microphone during a call, but only
  /// through the voice-recognition input, and echo cancelling would wipe
  /// out the other side of the call coming from the loudspeaker.
  static bool callHelper = false;

  /// Builds the recorder settings from the user's microphone choices.
  static RecordConfig configFor({
    required String extension,
    required String micMode,
    required String quality,
    required bool bluetooth,
    InputDevice? device,
  }) {
    final high = quality == 'high';
    final opus = extension == 'ogg';
    final winAac = !opus && Platform.isWindows;
    return _withMic(
      micMode: micMode,
      bluetooth: bluetooth,
      device: device,
      calls: callHelper,
      encoder: opus ? AudioEncoder.opus : AudioEncoder.aacLc,
      // Windows records AAC with its own encoder, which only takes 44.1 or
      // 48 kHz at 96 kbit/s or more.
      sampleRate: high || winAac ? 48000 : 16000,
      bitRate: winAac
          ? (high ? 160000 : 96000)
          : opus
          ? (high ? 64000 : 32000)
          : (high ? 128000 : 48000),
    );
  }

  /// Settings for a voice sample: 16 kHz WAV taken through the same
  /// microphone path and filters as a meeting, so a sample sounds like the
  /// same person does in a recording and voice matching stays accurate.
  static RecordConfig sampleConfig({
    required String micMode,
    required bool bluetooth,
    InputDevice? device,
  }) => _withMic(
    micMode: micMode,
    bluetooth: bluetooth,
    device: device,
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    bitRate: 256000,
  );

  static RecordConfig _withMic({
    required String micMode,
    required bool bluetooth,
    required InputDevice? device,
    required AudioEncoder encoder,
    required int sampleRate,
    required int bitRate,
    bool calls = false,
  }) {
    // Room is no longer a choice of its own ("Meeting room" on screen is
    // far); auto starts as room, and the recording screen moves it to far
    // when voices turn out too quiet.
    final room = micMode == 'room' || micMode == 'auto';
    final far = micMode == 'far';
    // A microphone plugged in: worn, or put by a loudspeaker. It cleans up
    // its own sound if at all, and the phone's filters are tuned for the
    // phone's own microphones.
    final external = device != null && device.type != InputDeviceType.builtIn;
    return RecordConfig(
      device: device,
      // Unplugged while recording: go on with the device's own microphone
      // rather than stop hearing the meeting.
      audioRouteChange: AudioRouteChangeMode.follow,
      encoder: encoder,
      sampleRate: sampleRate,
      bitRate: bitRate,
      numChannels: 1,
      // Room: Android's voice-recognition input, left unprocessed. Speech
      // recognition is more accurate on raw audio than on filtered audio,
      // and automatic gain would pump up background noise in every pause.
      // That input is quiet by design, though: on some phones (Samsung
      // Galaxy) a voice 3-5 m away arrives too faint to be recognised.
      // Far: the phone's normal microphone path, the one its own voice
      // recorder uses (several microphones, tuned by the maker), with
      // automatic gain so distant or quiet voices are lifted to a level a
      // recogniser can hear. No noise or echo filter, which would eat
      // quiet speech along with the noise.
      // Near: phone-call style cleanup for one person close to the phone.
      autoGain: !room,
      echoCancel: !room && !far && !calls && !external,
      noiseSuppress: !room && !far && !external,
      androidConfig: AndroidRecordConfig(
        audioSource: room || calls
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

  /// Records raw 16 kHz 16-bit mono sound for live transcription; the
  /// caller writes it to the meeting's WAV file.
  Future<Stream<Uint8List>> startStream({
    required String micMode,
    required bool bluetooth,
    InputDevice? device,
    required String title,
    required String text,
  }) async {
    await KeepAlive.instance.startRecording(title: title, text: text);
    _streamMicMode = micMode;
    _streamBluetooth = bluetooth;
    _streamDevice = device;
    _streamCalls = callHelper;
    _streamConfig = _withMic(
      micMode: micMode,
      bluetooth: bluetooth,
      device: device,
      calls: callHelper,
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      bitRate: 256000,
    );
    return _rec.startStream(_streamConfig!);
  }

  /// The microphone the next [restartStream] opens (null: the device's own
  /// pick).
  void useMic(InputDevice? device, {required bool bluetooth}) {
    _streamDevice = device;
    _streamBluetooth = bluetooth;
  }

  RecordConfig? _streamConfig;
  String _streamMicMode = 'room';
  bool _streamBluetooth = false;
  InputDevice? _streamDevice;
  bool _streamCalls = false;

  /// Opens the microphone again after it stopped sending sound (taken by
  /// another app, or the stream ended by itself). The notification service
  /// keeps running, so the meeting is never left unprotected.
  /// [micMode], when given, opens it with that microphone setting instead,
  /// e.g. "far" when voices turn out to be too quiet.
  Future<Stream<Uint8List>> restartStream({String? micMode}) async {
    if (_streamConfig == null) throw StateError('not streaming');
    if (micMode != null) _streamMicMode = micMode;
    // The "record during calls" helper may have been turned on since the
    // start (e.g. from the warning shown when a call took the microphone):
    // reopen with the input Android lets through during calls.
    _streamCalls = _streamCalls || callHelper;
    final config = _streamConfig = _withMic(
      micMode: _streamMicMode,
      bluetooth: _streamBluetooth,
      device: _streamDevice,
      calls: _streamCalls,
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      bitRate: 256000,
    );
    try {
      await _rec.stop().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('recorder: stop before restart failed: $e');
    }
    return _rec.startStream(config);
  }

  /// Keeps the app alive with the recording notification when nothing is
  /// taken from the microphone (device sound only).
  Future<void> keepAlive({required String title, required String text}) =>
      KeepAlive.instance.startRecording(title: title, text: text);

  /// Changes the recording notification, e.g. to warn that the microphone
  /// was taken away while the screen is off.
  Future<void> notify({required String title, required String text}) =>
      KeepAlive.instance.startRecording(title: title, text: text);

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

  /// The Play edition has no REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
  /// permission, so it opens the system list for the user to switch instead.
  static Future<bool> requestUnrestricted() async {
    if (!isAndroid) return true;
    if (isPlayEdition) return openSettings();
    return FlutterForegroundTask.requestIgnoreBatteryOptimization();
  }

  static Future<bool> openSettings() async =>
      isAndroid &&
      await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
}
