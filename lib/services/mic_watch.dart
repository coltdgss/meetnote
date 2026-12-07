import 'dart:io';

import 'package:flutter/services.dart';

import '../models.dart';

/// Finds stretches of dead microphone input from the level readings.
///
/// A real room never reads below about -90 dBFS, even when nobody speaks;
/// a microphone that Android has taken away returns exact zeros (-160 dBFS).
/// A gap counts once it lasts [minGap] seconds.
class SilenceWatch {
  SilenceWatch({this.thresholdDb = -110, this.minGap = 3});

  final double thresholdDb;
  final double minGap;

  final List<MicGap> gaps = [];
  double? _silentSince;
  double _lastT = 0;
  bool _sawCall = false;
  bool _sawSilenced = false;

  /// True while the microphone has been dead for at least [minGap] seconds.
  bool get alerting => _silentSince != null && _lastT - _silentSince! >= minGap;

  /// Why the current gap happens, while [alerting].
  String get reason => _sawCall
      ? 'call'
      : _sawSilenced
      ? 'silenced'
      : 'no_signal';

  /// Feeds one level reading taken at [t] seconds into the recording.
  /// [inCall] and [silenced] are hints from Android, when known.
  void add(
    double t, {
    required double db,
    bool inCall = false,
    bool silenced = false,
  }) {
    _lastT = t;
    if (db <= thresholdDb) {
      _silentSince ??= t;
      _sawCall |= inCall;
      _sawSilenced |= silenced;
    } else {
      _close(t);
    }
  }

  /// Closes an open gap, e.g. on pause or stop.
  void finish(double t) => _close(t);

  void _close(double t) {
    final since = _silentSince;
    if (since != null && t - since >= minGap) {
      gaps.add(MicGap(start: since, end: t, reason: reason));
    }
    _silentSince = null;
    _sawCall = false;
    _sawSilenced = false;
  }
}

/// Android microphone helpers that the recording plugin does not offer.
class MicPlatform {
  static const _channel = MethodChannel('meetnote/mic');

  /// Whether a call is active and whether Android is silencing a recording.
  static Future<({bool inCall, bool silenced})> status() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('status');
      return (inCall: r?['inCall'] == true, silenced: r?['silenced'] == true);
    } catch (_) {
      return (inCall: false, silenced: false);
    }
  }

  /// Free space where meetings are stored, in bytes; null when unknown.
  static Future<int?> freeBytes() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<int>('freeBytes');
    } catch (_) {
      return null;
    }
  }

  /// Opens this app's page in Android Settings, where a microphone permission
  /// that was refused for good can be turned back on.
  /// On Windows it opens the microphone privacy page instead.
  static Future<void> openAppSettings() async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', ['ms-settings:privacy-microphone']);
        return;
      }
      await _channel.invokeMethod('openSettings');
    } catch (_) {}
  }
}
