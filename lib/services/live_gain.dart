/// Automatic gain for the sound sent to live transcription.
///
/// Someone far from the microphone (or a laptop microphone set low) can
/// reach the recogniser at -45 dBFS or less. Cloud recognisers decide
/// themselves when someone is speaking, and so does the on-device voice
/// detector: speech that quiet is often taken for background noise and
/// nothing comes back, so the live transcript seems to stop. The recording
/// file itself is never changed; only the copy sent for live transcription
/// is lifted towards a normal speaking level.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'wav_writer.dart';

class LiveGain {
  /// Peak level speech is lifted to.
  static const targetDb = -14.0;

  /// Most it ever lifts (x16).
  static const maxGainDb = 24.0;

  /// The room's own noise is never lifted above this, so an empty room's
  /// hiss is not turned into something that sounds like a voice.
  static const noiseCeilingDb = -42.0;

  /// Quietest sound that may be a voice at all.
  static const quietestVoiceDb = -62.0;

  /// How fast the gain rises (dB per second of sound): slowly, so one
  /// quiet word does not make the next loud one jump.
  static const riseDbPerSec = 6.0;

  /// How fast it falls when the sound gets louder.
  static const fallDbPerSec = 20.0;

  /// Gain now, dB.
  double gainDb = 0;

  /// Level of the background noise, dBFS (null before any sound).
  double? get floorDb => _floor;
  double? _floor;

  /// Whether voices are being lifted a lot: someone is far from the
  /// microphone or speaks quietly.
  bool get boosting => gainDb >= 10;

  /// Whether [peakDb] stands out from the background enough to be a voice.
  bool _voice(double peakDb) {
    final f = _floor;
    return peakDb >= quietestVoiceDb && (f == null || peakDb >= f + 6);
  }

  /// [pcm] (16 kHz 16-bit mono) with the gain applied. Returns [pcm]
  /// itself when there is nothing to change.
  Uint8List apply(Uint8List pcm) {
    if (pcm.length < 2) return pcm;
    final sec = pcm.length / (liveSampleRate * 2);
    final peak = pcmDb(pcm);
    final voice = _voice(peak);
    // Background noise: follows the quietest moments down at once and
    // creeps up slowly, so speech never counts as noise for long.
    if (peak > -160) {
      final f = _floor;
      _floor = f == null || peak < f
          ? math.max(peak, -90.0)
          : math.min(f + 0.5 * sec, peak);
    }
    final from = gainDb;
    var to = from;
    final allowed = math.min(
      maxGainDb,
      math.max(0.0, noiseCeilingDb - (_floor ?? noiseCeilingDb)),
    );
    if (peak > -160 && peak + to > -3) {
      // About to clip: down at once.
      to = math.max(0.0, -3 - peak);
    } else if (voice) {
      final want = (targetDb - peak).clamp(0.0, allowed);
      to = want > to
          ? math.min(want, to + riseDbPerSec * sec)
          : math.max(want, to - fallDbPerSec * sec);
    } else if (to > allowed) {
      to = math.max(allowed, to - fallDbPerSec * sec);
    }
    gainDb = to;
    if (from < .05 && to < .05) return pcm;
    // The gain moves smoothly across the chunk so it never clicks.
    final a = math.pow(10, from / 20).toDouble();
    final b = math.pow(10, to / 20).toDouble();
    final src = ByteData.sublistView(pcm);
    final n = pcm.length ~/ 2;
    final out = Uint8List(n * 2);
    final dst = ByteData.sublistView(out);
    for (var i = 0; i < n; i++) {
      final g = a + (b - a) * i / n;
      final v = (src.getInt16(i * 2, Endian.little) * g).round();
      dst.setInt16(
        i * 2,
        v < -32768 ? -32768 : (v > 32767 ? 32767 : v),
        Endian.little,
      );
    }
    return out;
  }
}
