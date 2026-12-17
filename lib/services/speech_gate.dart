/// Keeps the transcript to what was really said.
///
/// Speech recognisers built on language models (Gemini above all) invent
/// words when they are given silence: "alo alo 1 2 3", "thanks for
/// watching", a whole sentence about testing the microphone. The app knows
/// how loud the recording was at every moment, so it can tell which parts
/// had any sound that could be speech, and drop lines that sit in silence.
library;

import '../models.dart';

/// Off in end-to-end tests, where the emulator's microphone hears only
/// silence but fake services answer with speech.
bool voiceGateEnabled = true;

/// Peak level (dBFS) from which a moment may hold speech. Low on purpose:
/// quiet or distant speech must never be dropped, so this only catches
/// real silence (a muted or idle microphone, an empty room).
const voiceDb = -45.0;

/// Quieter than [voiceDb], a moment still counts as speech when it stands
/// [aboveNoiseDb] over the background noise: a voice far from a quiet
/// microphone reaches only -50 to -60 dBFS, and dropping its lines made the
/// live transcript look as if it had stopped.
const quietVoiceDb = -62.0;
const aboveNoiseDb = 10.0;

/// Where in a recording there was sound loud enough to be speech, as
/// [start, end] stretches in seconds, oldest first.
class SpeechMap {
  SpeechMap([List<(double, double)>? spans]) : spans = spans ?? [];

  final List<(double, double)> spans;

  /// Quiet shorter than this between two loud moments joins them.
  static const joinGap = 0.8;

  double? _floor;

  /// Background noise level (dBFS) learned from the readings so far.
  double? get floorDb => _floor;

  /// Whether a reading of [db] may be speech, given the background noise.
  bool isVoice(double db) {
    if (db >= voiceDb) return true;
    final f = _floor;
    return db >= quietVoiceDb && f != null && db >= f + aboveNoiseDb;
  }

  /// Feeds one level reading: [db] was the peak over [sec] seconds that
  /// began at [t] seconds into the recording.
  void add(double t, double db, {double sec = 0.2}) {
    final voice = isVoice(db);
    // The noise follows the quietest readings down at once and creeps up
    // slowly (1 dB a second), so a long speech never becomes "noise".
    if (db > -160) {
      final f = _floor;
      _floor = f == null || db < f
          ? (db < -90 ? -90.0 : db)
          : (f + sec < db ? f + sec : db);
    }
    if (!voice) return;
    final end = t + sec;
    if (spans.isNotEmpty && t - spans.last.$2 <= joinGap) {
      final last = spans.removeLast();
      spans.add((last.$1, end > last.$2 ? end : last.$2));
    } else {
      spans.add((t, end));
    }
  }

  /// Seconds of the recording that may hold speech.
  double get seconds => spans.fold(0.0, (a, s) => a + (s.$2 - s.$1));

  /// Whether anything loud enough to be speech happened between [start]
  /// and [end], give or take [pad] seconds (recognisers' times are rough).
  bool heard(double start, double end, {double pad = 1.5}) {
    final a = start - pad, b = (end < start ? start : end) + pad;
    for (final s in spans) {
      if (s.$1 <= b && s.$2 >= a) return true;
    }
    return false;
  }

  /// The stretches rounded to a tenth of a second, to keep with the
  /// meeting.
  List<(double, double)> rounded() => [
    for (final s in spans) (_r(s.$1), _r(s.$2)),
  ];

  static double _r(double v) => (v * 10).roundToDouble() / 10;
}

/// A recording with less sound than this that could be speech is not sent
/// to be transcribed at all: there is nothing to hear, and a recogniser
/// would only make something up.
const minVoicedSec = 1.0;

/// Whether the recording described by [speech] holds no speech at all.
/// Unknown (null) counts as maybe speech.
bool isSilent(SpeechMap? speech) =>
    speech != null && speech.seconds < minVoicedSec;

/// Sentences recognisers are known to make up from silence or noise
/// (learned from subtitles of online videos), written as [normalize] gives
/// them. A line that says only this is dropped.
const knownInventions = [
  // Vietnamese
  'hay subscribe cho kenh ghien mi go de khong bo lo nhung video hap dan',
  'hay subscribe cho kenh',
  'cam on cac ban da theo doi',
  'cam on cac ban da xem video',
  'hen gap lai cac ban trong nhung video tiep theo',
  'dang ky kenh',
  'nho like va subscribe',
  // Japanese
  'ご視聴ありがとうございました',
  'チャンネル登録よろしくお願いします',
  'チャンネル登録お願いします',
  // English
  'thanks for watching',
  'thank you for watching',
  'please subscribe',
  'like and subscribe',
  'subtitles by the amara org community',
];

/// Lower case, Vietnamese marks taken off, punctuation and repeated spaces
/// gone, so that the same words compare equal however they were written.
String normalize(String text) {
  const from =
      'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
  const to =
      'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final b = StringBuffer();
  for (final ch in text.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'[\p{P}\p{S}]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Whether [text] is only one of the [knownInventions].
bool isKnownInvention(String text) {
  final n = normalize(text);
  if (n.isEmpty) return false;
  for (final k in knownInventions) {
    if (n == k) return true;
    // The sentence with a word or two around it ("ok cam on cac ban ...").
    if (n.contains(k) && n.length <= k.length + 12) return true;
  }
  return false;
}

/// The lines worth keeping: lines in a stretch with no sound that could be
/// speech are dropped when the levels are known ([speech] not null), and so
/// are lines that are only a sentence recognisers make up.
/// [pad] is how far a line's times may be off. When many lines of a
/// recording with real speech in it would go, the recogniser's times are
/// more likely off than the lines invented (long Gemini answers drift), so
/// only the known sentences are dropped then.
({List<Segment> kept, List<Segment> dropped}) dropInvented(
  List<Segment> segments,
  SpeechMap? speech, {
  double pad = 4,
  double maxShare = 0.3,
}) {
  bool silent(Segment s) =>
      speech != null && !speech.heard(s.start, s.end, pad: pad);
  var bySilence = speech != null;
  if (speech != null && speech.seconds >= 30) {
    final n = segments.where(silent).length;
    if (n > segments.length * maxShare) bySilence = false;
  }
  final kept = <Segment>[], dropped = <Segment>[];
  for (final s in segments) {
    if ((bySilence && silent(s)) || isKnownInvention(s.text)) {
      dropped.add(s);
    } else {
      kept.add(s);
    }
  }
  return (kept: kept, dropped: dropped);
}
