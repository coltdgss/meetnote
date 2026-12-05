/// How the app learns from the user's own corrections, so each meeting comes
/// out better than the last. Everything stays on the phone.
///
/// - Transcript fixes: when the user edits a line, the changed words become a
///   rule (wrong -> right) that is applied to later transcripts and whose
///   right spelling is sent to speech recognition.
/// - People: names given to speakers are remembered, sent to speech
///   recognition and used to suggest who is speaking next time.
/// - Lessons: feedback on a report ("this is not a fallacy", "summaries too
///   long") is added to the instructions of every later analysis.
library;

import '../models.dart';

final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _cjk = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);

/// A letter or digit of a language written with spaces between words.
bool _spacedWordChar(String c) => _wordChar.hasMatch(c) && !_cjk.hasMatch(c);

/// The one changed span between [before] and [after], widened to whole words
/// for languages with spaces. Returns null when nothing useful changed: a
/// pure insertion or deletion, several separate edits, or a long rewrite.
({String wrong, String right})? diffFix(String before, String after) {
  if (before == after) return null;
  var p = 0;
  while (p < before.length && p < after.length && before[p] == after[p]) {
    p++;
  }
  var e1 = before.length, e2 = after.length;
  while (e1 > p && e2 > p && before[e1 - 1] == after[e2 - 1]) {
    e1--;
    e2--;
  }
  // Only replacements teach anything: skip pure insertions and deletions.
  if (before.substring(p, e1).trim().isEmpty ||
      after.substring(p, e2).trim().isEmpty) {
    return null;
  }
  // Widen to word boundaries (never across Japanese text).
  while (p > 0 && _spacedWordChar(before[p - 1])) {
    p--;
  }
  while (e1 < before.length && _spacedWordChar(before[e1])) {
    e1++;
    e2++;
  }
  final wrong = before.substring(p, e1).trim();
  final right = after.substring(p, e2).trim();
  if (wrong.isEmpty || right.isEmpty || wrong == right) return null;
  if (wrong.length < 2 || wrong.length > 40 || right.length > 50) return null;
  if (wrong.split(RegExp(r'\s+')).length > 6) return null;
  // Numbers, dates and amounts change for real reasons: never learn them.
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(wrong)) return null;
  return (wrong: wrong, right: right);
}

RegExp _fixPattern(String wrong) {
  final esc = RegExp.escape(wrong);
  final head = _spacedWordChar(wrong[0]) ? r'(?<![\p{L}\p{N}])' : '';
  final tail = _spacedWordChar(wrong[wrong.length - 1])
      ? r'(?![\p{L}\p{N}])'
      : '';
  return RegExp('$head$esc$tail', unicode: true);
}

/// Applies the learned rules to a fresh transcript. Whole words only, and
/// each changed line keeps its original text.
({List<Segment> segments, int applied}) applyLearnedFixes(
  List<Segment> segments,
  Map<String, String> fixes,
) {
  if (fixes.isEmpty) return (segments: segments, applied: 0);
  final rules = [
    for (final e in fixes.entries)
      if (e.key.trim().length >= 2 && e.value.trim().isNotEmpty)
        (_fixPattern(e.key), e.value),
  ];
  var applied = 0;
  final out = [
    for (final s in segments)
      () {
        var text = s.text;
        for (final (re, right) in rules) {
          final next = text.replaceAll(re, right);
          if (next != text) {
            applied++;
            text = next;
          }
        }
        return text == s.text ? s : s.withText(text);
      }(),
  ];
  return (segments: out, applied: applied);
}

/// Parses lines like "sai -> đúng" (also "→" or "=>") from the settings editor.
Map<String, String> parseFixLines(String text) {
  final sep = RegExp(r'\s*(?:->|→|=>)\s*');
  final out = <String, String>{};
  for (final line in text.split('\n')) {
    final i = line.indexOf(sep);
    if (i < 0) continue;
    final wrong = line.substring(0, i).trim();
    final right = line.substring(i).replaceFirst(sep, '').trim();
    if (wrong.isNotEmpty && right.isNotEmpty) out[wrong] = right;
  }
  return out;
}

String fixLines(Map<String, String> fixes) =>
    fixes.entries.map((e) => '${e.key} → ${e.value}').join('\n');

/// The lessons block added to the analysis instructions.
String lessonsPrompt(List<String> lessons) {
  final l = lessons.where((x) => x.trim().isNotEmpty).toList();
  if (l.isEmpty) return '';
  return '''

FEEDBACK FROM THIS USER ON EARLIER REPORTS. Follow it unless it clearly does not apply to this meeting:
${l.map((x) => '- ${x.trim()}').join('\n')}''';
}
