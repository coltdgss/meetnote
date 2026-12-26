import 'dart:io';

import 'package:flutter/services.dart';
import 'package:record/record.dart' show InputDevice;

import '../edition.dart';
import '../models.dart';
import 'system_audio.dart';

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

/// Whether a microphone that hears nothing is no reason to warn: in an online
/// meeting people keep it muted until they speak, and the meeting itself is
/// recorded from the device. A call or another app taking the microphone
/// ([reason]) still is one, and so is a device that is silent too.
bool mutedInMeeting(
  SoundSource source, {
  required String reason,
  required bool systemQuiet,
}) => source == SoundSource.both && reason == 'no_signal' && !systemQuiet;

/// The parts of [m] to show as recorded without sound.
///
/// [Meeting.micGaps] says when the microphone alone was dead. With device
/// sound recorded too, a muted microphone loses nothing while the meeting is
/// heard, so only long stretches where neither side had sound are left
/// (reason no_sound). Gaps a moment apart are shown as one.
List<MicGap> silentGaps(Meeting m, {double join = 2, double minSec = 60}) {
  final both = m.soundSource == SoundSource.both.name;
  // Without the levels, the transcript tells where something was heard.
  final heard = m.voiced ?? [for (final s in m.segments) (s.start, s.end)];
  final parts = <MicGap>[];
  for (final g in m.micGaps) {
    if (!both || g.reason != 'no_signal') {
      parts.add(g);
      continue;
    }
    var from = g.start;
    void silent(double to) {
      if (to > from) {
        parts.add(MicGap(start: from, end: to, reason: 'no_sound'));
      }
    }

    for (final (a, b) in heard) {
      if (b <= from) continue;
      if (a >= g.end) break;
      silent(a);
      from = b;
    }
    silent(g.end);
  }
  final out = <MicGap>[];
  for (final g in parts) {
    final last = out.lastOrNull;
    if (last != null &&
        last.reason == g.reason &&
        g.start - last.end <= join &&
        // Sound between two quiet moments is not a gap, however short.
        (g.reason != 'no_sound' ||
            !heard.any((h) => h.$1 < g.start && h.$2 > last.end))) {
      out.last = MicGap(start: last.start, end: g.end, reason: g.reason);
    } else {
      out.add(g);
    }
  }
  return [
    for (final g in out)
      if (g.reason != 'no_sound' || g.end - g.start >= minSec) g,
  ];
}

/// Notices a recording that hears nothing useful, so the screen can say so
/// while there is still time to fix it.
///
/// Unlike [SilenceWatch], which catches a dead microphone (exact zeros),
/// this catches a live input that is simply too quiet: a microphone in a
/// silent room while the meeting plays in headphones, or device sound that
/// stays silent because the meeting plays on another output.
class QuietWatch {
  QuietWatch({
    this.loudDb = -50,
    this.after = 10,
    this.systemLoudDb = -60,
    this.systemAfter = 20,
  });

  /// A reading above this counts as sound.
  final double loudDb;

  /// Seconds without sound before [quiet] turns on.
  final double after;
  final double systemLoudDb;
  final double systemAfter;

  double _t = 0;
  double _lastLoud = 0;
  double _lastSystemLoud = 0;
  bool _sawSystem = false;

  /// Nothing audible for [after] seconds.
  bool get quiet => _t - _lastLoud >= after;

  /// Device sound was measured but stayed silent for [systemAfter] seconds.
  bool get systemQuiet => _sawSystem && _t - _lastSystemLoud >= systemAfter;

  /// Feeds one reading taken at [t] seconds: [db] is the recorded sound,
  /// [systemDb] the device sound alone when it is recorded.
  void add(double t, {required double db, double? systemDb}) {
    _t = t;
    if (db > loudDb) _lastLoud = t;
    if (systemDb != null) {
      _sawSystem = true;
      if (systemDb > systemLoudDb) _lastSystemLoud = t;
    }
  }

  /// Starts counting again, e.g. after a pause.
  void restart(double t) {
    _t = t;
    _lastLoud = t;
    _lastSystemLoud = t;
  }
}

/// Android's view of the microphone, polled while recording.
typedef MicStatus = ({
  bool inCall,
  bool silenced,
  bool speaker,
  bool callHelper,
});

const MicStatus noMicStatus = (
  inCall: false,
  silenced: false,
  speaker: false,
  callHelper: false,
);

/// Android microphone helpers that the recording plugin does not offer.
class MicPlatform {
  static const _channel = MethodChannel('meetnote/mic');

  /// Whether a call is active, whether Android is silencing a recording,
  /// whether the call plays on the loudspeaker, and whether the "record
  /// during calls" helper is on.
  static Future<MicStatus> status() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('status');
      return (
        inCall: r?['inCall'] == true,
        silenced: r?['silenced'] == true,
        speaker: r?['speaker'] == true,
        callHelper: r?['callHelper'] == true,
      );
    } catch (_) {
      return noMicStatus;
    }
  }

  /// The microphone Android really records from now, which can differ from
  /// the one asked for; null when unknown.
  static Future<InputDevice?> recordingFrom() async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>(
        'recordingFrom',
      );
      return r == null ? null : InputDevice.fromMap({...r, 'id': r['type']});
    } catch (_) {
      return null;
    }
  }

  /// Whether the "record during calls" helper (an accessibility service
  /// that does nothing itself) is turned on. Android only lets an app with
  /// one keep the microphone while a phone or Zalo/Zoom/Meet... call runs.
  static Future<bool> callHelperEnabled() async {
    if (!Platform.isAndroid || isPlayEdition) return false;
    try {
      return await _channel.invokeMethod<bool>('callHelper') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's Accessibility settings, where the helper is turned on.
  static Future<bool> openCallHelper() async {
    try {
      return await _channel.invokeMethod<bool>('openCallHelper') ?? false;
    } catch (_) {
      return false;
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

  /// Opens the phone's storage settings, where space can be freed.
  static Future<void> openStorage() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openStorage');
    } catch (_) {
      await openAppSettings();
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
