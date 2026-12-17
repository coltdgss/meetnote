/// Keeps the microphone ("me") and the device's sound ("the others") apart
/// when both are recorded:
///  - [EchoGate] turns the microphone down while it only hears the
///    loudspeakers, so a meeting played aloud is not recorded twice
///    (once directly, once a moment later through the microphone);
///  - [ChannelLevels] writes the loudness of each side every 100 ms next to
///    the recording, a few kilobytes a minute;
///  - [labelBySide] uses those levels after transcription to tell the
///    speakers on the microphone from the speakers in the call, and to
///    split a speaker label recognition gave to both.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models.dart';

const _rate = 16000;

/// Samples in one gate frame (10 ms).
const _frame = _rate ~/ 100;

/// Mean square (0..1) of 16-bit little-endian samples [from]..[to).
double _energy(ByteData d, int from, int to) {
  if (to <= from) return 0;
  var sum = 0.0;
  for (var i = from; i < to; i++) {
    final v = d.getInt16(i * 2, Endian.little) / 32768.0;
    sum += v * v;
  }
  return sum / (to - from);
}

/// Mean square of a whole chunk of 16-bit samples.
double pcmEnergy(Uint8List pcm) =>
    _energy(ByteData.sublistView(pcm), 0, pcm.length ~/ 2);

/// Echo suppression for the microphone, with the device's own sound as the
/// reference.
///
/// It learns how much of the loudspeakers the microphone picks up (the
/// "coupling": very little with headphones, a lot with laptop speakers), as
/// a low percentile of mic/device loudness while the device plays. A 10 ms
/// frame of microphone no louder than that echo (plus a margin) is turned
/// down; anything clearly louder, i.e. someone speaking in the room, passes
/// untouched. The device sound reaches the app in bursts, so the reference
/// is the loudest device sound of the last 0.3 s (and of what is
/// already queued, see [process]'s `ahead`).
class EchoGate {
  EchoGate({this.floor = .1, this.marginDb = 6});

  /// Gain of a frame judged to be echo only (0.1 = -20 dB).
  final double floor;

  /// How much louder than the expected echo the microphone must be to count
  /// as someone speaking.
  final double marginDb;

  /// Device sound below this (mean square, about -50 dBFS) is "not playing".
  static const _activeSys = 1e-5;

  /// Frames of device loudness kept as reference (0.3 s): long enough for
  /// the echo's delay, short enough that someone answering right after the
  /// call goes quiet is not taken for its echo.
  static const _history = 30;

  /// Frames of steady device sound needed to learn from (100 ms).
  static const _short = 10;

  /// Frames of mic/device ratios the coupling is learnt from (20 s).
  static const _window = 2000;

  /// Ratios seen before the gate starts working (1 s of device sound).
  static const _minSeen = 100;

  final _sysHist = Float64List(_history);
  int _histAt = 0;

  // Histogram of ratios in 1 dB steps from -90 to +20 dB.
  static const _lowDb = -90;
  static const _bins = 111;
  final _counts = Int32List(_bins);
  final _ring = Int16List(_window);
  int _ringAt = 0;
  int _seen = 0;

  double _gain = 1;
  int _hold = 0;

  /// Coupling in dB (microphone vs device), or null while still learning.
  double? get couplingDb {
    if (_seen < _minSeen) return null;
    // 30th percentile: below most frames where someone also spoke into the
    // microphone, above the odd frame where the echo had not arrived yet.
    final want = (math.min(_seen, _window) * .3).ceil();
    var acc = 0;
    for (var i = 0; i < _bins; i++) {
      acc += _counts[i];
      if (acc >= want) return (_lowDb + i).toDouble();
    }
    return (_lowDb + _bins - 1).toDouble();
  }

  /// Gain of the last frame (1: untouched).
  double lastGain = 1;

  /// Returns [mic] with the echo of [sys] (the same stretch of device sound,
  /// same length) turned down. [ahead] is the loudness (mean square) of
  /// device sound already received but not yet mixed, which the microphone
  /// may have heard already.
  Uint8List process(Uint8List mic, Uint8List sys, {double ahead = 0}) {
    final n = math.min(mic.length, sys.length) ~/ 2;
    if (n == 0) return mic;
    final md = ByteData.sublistView(mic);
    final sd = ByteData.sublistView(sys);
    final out = Uint8List.fromList(mic);
    final od = ByteData.sublistView(out);
    for (var f = 0; f < n; f += _frame) {
      final end = math.min(n, f + _frame);
      final micE = _energy(md, f, end);
      final sysE = _energy(sd, f, end);
      _sysHist[_histAt] = sysE;
      _histAt = (_histAt + 1) % _history;
      var ref = ahead;
      for (final v in _sysHist) {
        if (v > ref) ref = v;
      }
      // Learnt only while the device has played without a break for the
      // last 100 ms: the echo (a few tens of ms late) is surely in the
      // microphone then, and a pause in the call is not taken for a
      // microphone that hears nothing of it.
      var shortMax = 0.0;
      var shortMin = double.infinity;
      for (var k = 1; k <= _short; k++) {
        final v = _sysHist[(_histAt - k + _history) % _history];
        if (v > shortMax) shortMax = v;
        if (v < shortMin) shortMin = v;
      }
      if (shortMin > _activeSys) {
        _learn(micE <= 0 ? -200.0 : _db(micE / shortMax));
      }
      var target = 1.0;
      final c = couplingDb;
      if (c != null && ref > _activeSys) {
        final ratioDb = micE <= 0 ? -200.0 : _db(micE / ref);
        if (ratioDb < c + marginDb) target = floor;
      }
      // Opens at once, so the first syllable is never cut; closes only after
      // 150 ms without speech and then over a few frames, so word endings
      // and the pauses between words are kept.
      final from = _gain;
      if (target >= 1) {
        _gain = 1;
        _hold = 15;
      } else if (_hold > 0) {
        _hold--;
      } else {
        _gain = math.max(target, _gain * .7);
      }
      lastGain = _gain;
      if (from == 1 && _gain == 1) continue;
      final len = end - f;
      for (var i = 0; i < len; i++) {
        final g = from + (_gain - from) * (i + 1) / len;
        final at = (f + i) * 2;
        od.setInt16(
          at,
          (md.getInt16(at, Endian.little) * g).round(),
          Endian.little,
        );
      }
    }
    return out;
  }

  void _learn(double ratioDb) {
    final bin = (ratioDb.round() - _lowDb).clamp(0, _bins - 1);
    if (_seen >= _window) _counts[_ring[_ringAt]]--;
    _ring[_ringAt] = bin;
    _counts[bin]++;
    _ringAt = (_ringAt + 1) % _window;
    _seen++;
  }

  void reset() {
    _sysHist.fillRange(0, _history, 0);
    _counts.fillRange(0, _bins, 0);
    _seen = 0;
    _ringAt = 0;
    _gain = 1;
    _hold = 0;
  }
}

double _db(double meanSquare) =>
    meanSquare <= 0 ? -200 : 10 * math.log(meanSquare) / math.ln10;

/// Samples in one level frame (100 ms).
const levelFrameSamples = _rate ~/ 10;

/// Seconds in one level frame.
const levelFrameSec = .1;

/// Name of the level file inside a meeting's folder.
const channelLevelsFile = 'channels.lvl';

/// One level as a byte: dBFS rounded, -127..0, as a signed byte.
int _levelByte(double meanSquare) => _db(meanSquare).round().clamp(-127, 0);

/// Writes the loudness of the microphone and of the device's sound, every
/// 100 ms of the recording, as two signed bytes (dBFS). It follows the
/// recording's own timeline, so frame i covers i/10..(i+1)/10 seconds of
/// the WAV file. Appended as it goes: an interrupted meeting keeps what was
/// written.
class ChannelLevels {
  ChannelLevels(this.path);
  final String path;
  IOSink? _sink;
  double _mic = 0;
  double _sys = 0;
  int _count = 0;
  final _pending = BytesBuilder();

  Future<void> open() async {
    _sink = File(path).openWrite();
  }

  /// Adds the same stretch of microphone and device sound (null: silence).
  void add(Uint8List? mic, Uint8List? sys, int bytes) {
    final n = bytes ~/ 2;
    final md = mic == null ? null : ByteData.sublistView(mic);
    final sd = sys == null ? null : ByteData.sublistView(sys);
    var i = 0;
    while (i < n) {
      final take = math.min(n - i, levelFrameSamples - _count);
      if (md != null) {
        _mic += _energy(md, i, math.min(i + take, mic!.length ~/ 2)) * take;
      }
      if (sd != null) {
        _sys += _energy(sd, i, math.min(i + take, sys!.length ~/ 2)) * take;
      }
      _count += take;
      i += take;
      if (_count == levelFrameSamples) {
        _pending
          ..addByte(_levelByte(_mic / _count) & 0xff)
          ..addByte(_levelByte(_sys / _count) & 0xff);
        _mic = 0;
        _sys = 0;
        _count = 0;
      }
    }
    if (_pending.length >= 20) {
      try {
        _sink?.add(_pending.takeBytes());
      } catch (_) {}
    }
  }

  Future<void> close() async {
    final s = _sink;
    _sink = null;
    if (s == null) return;
    try {
      if (_pending.isNotEmpty) s.add(_pending.takeBytes());
      await s.flush();
      await s.close();
    } catch (_) {}
  }
}

/// Levels read back: dBFS of the microphone and the device, per 100 ms.
class SideLevels {
  SideLevels(this.mic, this.sys);
  final Int8List mic;
  final Int8List sys;

  int get length => math.min(mic.length, sys.length);

  static SideLevels parse(Uint8List bytes) {
    final n = bytes.length ~/ 2;
    final mic = Int8List(n);
    final sys = Int8List(n);
    final d = ByteData.sublistView(bytes);
    for (var i = 0; i < n; i++) {
      mic[i] = d.getInt8(i * 2);
      sys[i] = d.getInt8(i * 2 + 1);
    }
    return SideLevels(mic, sys);
  }

  static Future<SideLevels?> read(String path) async {
    final f = File(path);
    if (!await f.exists()) return null;
    final bytes = await f.readAsBytes();
    if (bytes.length < 2) return null;
    return Isolate.run(() => parse(bytes));
  }

  /// Which side [start]..[end] seconds were heard on: 'mic', 'system', or
  /// null when both or neither.
  String? sideOf(double start, double end) {
    final a = (start / levelFrameSec).floor().clamp(0, length);
    final b = (end / levelFrameSec).ceil().clamp(0, length);
    var m = 0.0;
    var s = 0.0;
    for (var i = a; i < b; i++) {
      m += math.pow(10, mic[i] / 10);
      s += math.pow(10, sys[i] / 10);
    }
    final frames = b - a;
    if (frames <= 0) return null;
    // Neither side reached about -55 dBFS on average: nothing to go by.
    const quiet = 3.2e-6;
    if (m / frames < quiet && s / frames < quiet) return null;
    if (m > s * 2) return 'mic';
    if (s > m * 2) return 'system';
    return null;
  }

  /// Whether the device played anything worth telling apart from the
  /// microphone (more than 2 s above -45 dBFS).
  bool get hasSystem {
    var n = 0;
    for (var i = 0; i < length; i++) {
      if (sys[i] > -45 && ++n > 20) return true;
    }
    return false;
  }
}

/// Speaker sides found by [labelBySide].
const sideMe = 'me';
const sideRoom = 'room';
const sideRemote = 'remote';

/// Tells each speaker label's side from [levels], and moves lines heard on
/// the other side than most of their label's lines to a label of that side
/// (recognition often gives the person at the microphone and a voice in the
/// call the same label, above all when the call plays through
/// loudspeakers). Returns the new lines and, per label, [sideMe] (the one
/// speaker on the microphone), [sideRoom] (one of several there) or
/// [sideRemote] (in the call). Labels with no clear side are left out.
({List<Segment> segments, Map<String, String> sides}) labelBySide(
  List<Segment> segments,
  SideLevels levels,
) {
  if (segments.isEmpty || !levels.hasSystem) {
    return (segments: segments, sides: const {});
  }
  final sideOf = [for (final s in segments) levels.sideOf(s.start, s.end)];
  // Seconds of each label on each side.
  final secs = <String, Map<String, double>>{};
  for (var i = 0; i < segments.length; i++) {
    final side = sideOf[i];
    if (side == null) continue;
    final s = segments[i];
    final m = secs.putIfAbsent(s.speaker, () => {});
    m[side] = (m[side] ?? 0) + math.max(.1, s.end - s.start);
  }
  String? majority(String label) {
    final m = secs[label];
    if (m == null) return null;
    final mic = m['mic'] ?? 0;
    final sys = m['system'] ?? 0;
    if (mic >= sys * 2) return 'mic';
    if (sys >= mic * 2) return 'system';
    return null;
  }

  final labels = <String>[];
  for (final s in segments) {
    if (!labels.contains(s.speaker)) labels.add(s.speaker);
  }
  final major = {for (final l in labels) l: majority(l)};
  // A line on the wrong side goes to the one label of that side if there
  // is exactly one, else to a new label for its old label and side.
  String? onlyOf(String side) {
    final of = [
      for (final l in labels)
        if (major[l] == side) l,
    ];
    return of.length == 1 ? of.first : null;
  }

  final used = {...labels};
  final moved = <String, String>{};
  String newLabel() {
    for (var i = 0; ; i++) {
      final l = i < 26 ? String.fromCharCode(65 + i) : 'S${i - 25}';
      if (used.add(l)) return l;
    }
  }

  final out = <Segment>[];
  for (var i = 0; i < segments.length; i++) {
    final s = segments[i];
    final side = sideOf[i];
    final own = major[s.speaker];
    // Only a clear contradiction moves a line, and only a line long enough
    // to judge (short "ừ"s are left where recognition put them).
    if (side == null || own == null || side == own || s.end - s.start < 1) {
      out.add(s);
      continue;
    }
    final key = '${s.speaker}|$side';
    final to = moved[key] ??= onlyOf(side) ?? newLabel();
    major[to] ??= side;
    out.add(s.withSpeaker(to));
  }
  final micLabels = [
    for (final e in major.entries)
      if (e.value == 'mic' && out.any((s) => s.speaker == e.key)) e.key,
  ];
  final sides = <String, String>{};
  for (final e in major.entries) {
    if (!out.any((s) => s.speaker == e.key)) continue;
    if (e.value == 'system') sides[e.key] = sideRemote;
    if (e.value == 'mic') {
      sides[e.key] = micLabels.length == 1 ? sideMe : sideRoom;
    }
  }
  return (segments: out, sides: sides);
}
