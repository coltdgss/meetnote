/// Changes to a meeting's transcript made by the user, and what they mean
/// for the report: line numbers of doubts move with the lines, quotes are
/// checked again against the new text, and the report is marked as out of
/// date until it is analysed again.
library;

import '../models.dart';
import 'live_stt.dart' show inSpans;
import 'verify.dart';

/// Call after any change to [m.segments]: checks the report's quotes against
/// the new transcript and marks the analysis as out of date.
void transcriptChanged(Meeting m) {
  final a = m.analysis;
  if (a == null) return;
  m.analysis = verifyAnalysis(a, m.segments);
  m.analysisStale = true;
}

/// Removes line [i], for example noise that was heard as words.
void deleteLine(Meeting m, int i) {
  if (i < 0 || i >= m.segments.length) return;
  m.segments = [...m.segments]..removeAt(i);
  m.doubts = [
    for (final d in m.doubts)
      if (d.line < i)
        d
      else if (d.line > i)
        Doubt(line: d.line - 1, kind: d.kind, text: d.text, hint: d.hint),
  ];
  transcriptChanged(m);
}

bool _isCjk(String ch) => RegExp(r'[぀-ヿ㐀-鿿＀-￯]').hasMatch(ch);

/// Joins two pieces of text: Japanese needs no space between them.
String joinText(String a, String b) {
  a = a.trim();
  b = b.trim();
  if (a.isEmpty) return b;
  if (b.isEmpty) return a;
  final tight = _isCjk(a[a.length - 1]) || _isCjk(b[0]);
  return tight ? '$a$b' : '$a $b';
}

/// Joins line [i] with the next line, which keeps the speaker of line [i].
/// For a sentence that speech recognition cut in two.
void mergeWithNext(Meeting m, int i) {
  if (i < 0 || i + 1 >= m.segments.length) return;
  final a = m.segments[i], b = m.segments[i + 1];
  final joined = Segment(
    speaker: a.speaker,
    text: joinText(a.text, b.text),
    start: a.start,
    end: b.end > a.end ? b.end : a.end,
    original: a.original == null && b.original == null
        ? null
        : joinText(a.original ?? a.text, b.original ?? b.text),
    confidence: switch ((a.confidence, b.confidence)) {
      (final x?, final y?) => x < y ? x : y,
      (final x, final y) => x ?? y,
    },
    unsure: [...a.unsure, ...b.unsure],
    translation: a.translation == null && b.translation == null
        ? null
        : joinText(a.translation ?? '', b.translation ?? ''),
    lang: a.lang ?? b.lang,
    translationDoubt: a.translationDoubt || b.translationDoubt,
  );
  m.segments = [...m.segments]
    ..[i] = joined
    ..removeAt(i + 1);
  m.doubts = [
    for (final d in m.doubts)
      if (d.line <= i)
        d
      else
        Doubt(line: d.line - 1, kind: d.kind, text: d.text, hint: d.hint),
  ];
  transcriptChanged(m);
}

/// Splits line [i] at character [at]; the time is shared in proportion to
/// the text. For two speakers that speech recognition put in one line.
void splitLine(Meeting m, int i, int at) {
  if (i < 0 || i >= m.segments.length) return;
  final s = m.segments[i];
  final first = s.text.substring(0, at).trim();
  final second = s.text.substring(at).trim();
  if (first.isEmpty || second.isEmpty) return;
  final mid = s.start + (s.end - s.start) * (at / s.text.length);
  m.segments = [...m.segments]
    ..[i] = Segment(
      speaker: s.speaker,
      text: first,
      start: s.start,
      end: mid,
      confidence: s.confidence,
      unsure: [
        for (final w in s.unsure)
          if (first.contains(w)) w,
      ],
      // Where to cut it is not known: it stays whole with the first part.
      translation: s.translation,
      lang: s.lang,
      translationDoubt: s.translationDoubt,
    )
    ..insert(
      i + 1,
      Segment(
        speaker: s.speaker,
        text: second,
        start: mid,
        end: s.end,
        confidence: s.confidence,
        unsure: [
          for (final w in s.unsure)
            if (second.contains(w)) w,
        ],
        lang: s.lang,
      ),
    );
  m.doubts = [
    for (final d in m.doubts)
      if (d.line < i)
        d
      else if (d.line > i)
        Doubt(line: d.line + 1, kind: d.kind, text: d.text, hint: d.hint)
      else
        Doubt(
          line: second.contains(d.text) && !first.contains(d.text) ? i + 1 : i,
          kind: d.kind,
          text: d.text,
          hint: d.hint,
        ),
  ];
  transcriptChanged(m);
}

/// Puts [fresh] in place of the lines the device heard in [span]. Speakers
/// stay who they were: each new line gets the speaker of the old line it
/// shares the most time with.
void replaceSpan(Meeting m, MicGap span, List<Segment> fresh) {
  final old = [
    for (final x in m.segments)
      if (inSpans([span], x)) x,
  ];
  String who(Segment n) {
    var best = '?', most = double.negativeInfinity;
    for (final o in old) {
      final shared =
          (n.end < o.end ? n.end : o.end) -
          (n.start > o.start ? n.start : o.start);
      if (shared > most) (best, most) = (o.speaker, shared);
    }
    return best;
  }

  final doubts = {
    for (final d in m.doubts)
      if (d.line >= 0 && d.line < m.segments.length) d: m.segments[d.line],
  };
  m.segments = [
    for (final x in m.segments)
      if (!old.contains(x)) x,
    for (final n in fresh) n.withSpeaker(who(n)),
  ]..sort((a, b) => a.start.compareTo(b.start));
  m.doubts = [
    for (final MapEntry(key: d, value: line) in doubts.entries)
      if (m.segments.indexWhere((x) => identical(x, line)) case final i
          when i >= 0)
        Doubt(line: i, kind: d.kind, text: d.text, hint: d.hint),
  ];
  m.deviceSpans = [
    for (final g in m.deviceSpans)
      if (g.start != span.start) g,
  ];
  transcriptChanged(m);
}
