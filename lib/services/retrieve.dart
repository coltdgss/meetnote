/// Finds the transcript passages that best match a question, across many
/// meetings, on the phone and without any AI call (keyword ranking, BM25).
/// The question then goes to the AI with only those passages, instead of
/// whole transcripts: cheaper, faster, and every passage can be cited.
library;

import 'dart:math' as math;

import '../models.dart';
import '../search.dart';

/// A few consecutive transcript lines of one meeting.
class Passage {
  Passage(this.meeting, this.first, this.last, this.text);
  final Meeting meeting;

  /// Line numbers (from 1), as the report's citations use them.
  final int first;
  final int last;
  final String text;
}

/// Lines per passage, and the most characters one passage holds.
const passageLines = 8;
const passageChars = 1500;

/// Passages of [m]'s transcript.
List<Passage> passagesOf(Meeting m) {
  final out = <Passage>[];
  final segs = m.segments;
  var i = 0;
  while (i < segs.length) {
    final b = StringBuffer();
    final from = i;
    while (i < segs.length &&
        i - from < passageLines &&
        (b.isEmpty || b.length + segs[i].text.length < passageChars)) {
      final s = segs[i];
      b.writeln(
        '[#${i + 1} ${fmtTime(s.start)}] ${m.speakerName(s.speaker)}: ${s.text}',
      );
      i++;
    }
    out.add(Passage(m, from + 1, i, b.toString()));
  }
  return out;
}

final _cjk = RegExp(r'[぀-ヿ㐀-鿿豈-﫿ｦ-ﾟ]');
final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// Search terms of [text]: words without accents or case, and pairs of
/// neighbouring characters for Japanese, which has no spaces.
List<String> searchTerms(String text) {
  final out = <String>[];
  for (final m in _word.allMatches(foldText(text))) {
    final w = m.group(0)!;
    final chars = w.runes.map(String.fromCharCode).toList();
    final cjk = chars.where(_cjk.hasMatch).length;
    if (cjk == 0) {
      if (w.length >= 2) out.add(w);
      continue;
    }
    if (chars.length == 1) {
      out.add(w);
      continue;
    }
    for (var k = 0; k + 1 < chars.length; k++) {
      out.add('${chars[k]}${chars[k + 1]}');
    }
  }
  return out;
}

/// Words too common to say anything about a question.
const _stop = {
  'la',
  'va',
  'cua',
  'co',
  'khong',
  'nhung',
  'cac',
  'mot',
  'cho',
  'duoc',
  'trong',
  'thi',
  'nay',
  'do',
  'voi',
  'de',
  'gi',
  'nao',
  've',
  'da',
  'se',
  'the',
  'and',
  'of',
  'to',
  'in',
  'is',
  'what',
  'did',
  'was',
  'for',
  'on',
};

/// The [limit] passages of [meetings] that best match [question], best
/// first, together at most [maxChars] characters.
List<Passage> retrieve(
  String question,
  List<Meeting> meetings, {
  int limit = 12,
  int maxChars = 18000,
}) {
  final q = searchTerms(question).where((t) => !_stop.contains(t)).toSet();
  if (q.isEmpty) return const [];
  final docs = <(Passage, Map<String, int>, int)>[];
  for (final m in meetings) {
    for (final p in passagesOf(m)) {
      final terms = searchTerms(p.text);
      final tf = <String, int>{};
      for (final t in terms) {
        if (q.contains(t)) tf[t] = (tf[t] ?? 0) + 1;
      }
      docs.add((p, tf, terms.length));
    }
  }
  if (docs.isEmpty) return const [];
  final avg = docs.fold<int>(0, (a, d) => a + d.$3) / docs.length;
  final df = <String, int>{
    for (final t in q) t: docs.where((d) => d.$2.containsKey(t)).length,
  };
  const k1 = 1.2, b = 0.75;
  double score((Passage, Map<String, int>, int) d) {
    var s = 0.0;
    for (final e in d.$2.entries) {
      final n = df[e.key]!;
      final idf = math.log(1 + (docs.length - n + .5) / (n + .5));
      final f = e.value;
      s +=
          idf *
          f *
          (k1 + 1) /
          (f + k1 * (1 - b + b * d.$3 / (avg == 0 ? 1 : avg)));
    }
    return s;
  }

  final ranked = [
    for (final d in docs)
      if (d.$2.isNotEmpty) (d.$1, score(d)),
  ]..sort((x, y) => y.$2.compareTo(x.$2));
  final out = <Passage>[];
  var chars = 0;
  for (final (p, _) in ranked) {
    if (out.length >= limit || chars + p.text.length > maxChars) break;
    out.add(p);
    chars += p.text.length;
  }
  return out;
}
