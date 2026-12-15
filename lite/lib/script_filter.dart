import 'japanese_kanji.dart';
import 'models.dart';

/// Some packs, Dolphin above all, sometimes write a few words in another
/// language's alphabet when the audio is noisy: Hindi, Russian or Korean
/// letters in a Japanese meeting. Those words are never right, so for the
/// languages below they are taken out of the working copy. The engine's
/// own words stay in the original, which the user can restore.
///
/// Only whole alphabets that the language never uses are removed. Latin
/// letters stay (names, product words, "OK"), and so do digits and
/// punctuation. Chinese shares Han characters with Japanese, so a run of
/// Han characters is removed only when it holds one that Japanese never
/// writes, such as the simplified 现 or 这 (see [japaneseKanji]).
const Map<String, List<String>> allowedScripts = {
  'ja': ['Hiragana', 'Katakana', 'Han', 'Latin'],
};

final Map<String, RegExp> _foreign = {
  for (final e in allowedScripts.entries) e.key: _foreignPattern(e.value),
};

RegExp _foreignPattern(List<String> scripts) {
  final keep = [
    for (final s in scripts) '\\p{Script_Extensions=$s}',
    r'\p{Script=Common}',
    r'\p{Script=Inherited}',
  ].join();
  // A run of letters or digits from any other alphabet, with the marks
  // that belong to it.
  final letter = '(?![$keep])[\\p{L}\\p{N}]';
  return RegExp('$letter(?:$letter|\\p{M})*', unicode: true);
}

/// For each language, the Han characters it writes. A run of Han
/// characters with any other one in it is Chinese.
final Map<String, Set<int>> _kanji = {'ja': japaneseKanji.runes.toSet()};

final _hanRun = RegExp(r'\p{Script=Han}+', unicode: true);

Iterable<Match> _chinese(String text, Set<int> kanji) => _hanRun
    .allMatches(text)
    .where((m) => m.group(0)!.runes.any((c) => !kanji.contains(c)));

final _space = RegExp(r'\s+');
final _wordy = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Whether [lang] has a list of alphabets to keep.
bool filtersScripts(String lang) => _foreign.containsKey(lang.split('-').first);

/// [text] without words in alphabets that [lang] never uses. Text in other
/// languages is returned as it was.
String dropForeignScripts(String text, String lang) {
  final base = lang.split('-').first;
  final re = _foreign[base];
  if (re == null) return text;
  var out = text.replaceAll(re, ' ');
  final kanji = _kanji[base];
  if (kanji != null) {
    final runs = _chinese(out, kanji).toList();
    for (final m in runs.reversed) {
      out = out.replaceRange(m.start, m.end, ' ');
    }
  }
  if (out == text) return text;
  out = out.replaceAll(_space, ' ').trim();
  // Nothing but punctuation left: the line had no real words.
  return _wordy.hasMatch(out) ? out : '';
}

/// How many letters in [text] come from alphabets that [lang] never uses.
/// Han characters in runs that are Chinese count too.
int foreignLetters(String text, String lang) {
  final base = lang.split('-').first;
  final re = _foreign[base];
  if (re == null) return 0;
  var n = 0;
  for (final m in re.allMatches(text)) {
    n += m.group(0)!.runes.length;
  }
  final kanji = _kanji[base];
  if (kanji != null) {
    for (final m in _chinese(text, kanji)) {
      n += m.group(0)!.runes.length;
    }
  }
  return n;
}

/// The transcript with [dropForeignScripts] applied to each line in its
/// own language. Lines that end up empty are left out.
List<Segment> dropForeignScriptsIn(Meeting m, List<Segment> segs) => [
  for (final s in segs)
    if (dropForeignScripts(s.text, m.segLang(s)) case final t when t.isNotEmpty)
      Segment(
        start: s.start,
        end: s.end,
        text: t,
        speaker: s.speaker,
        lang: s.lang,
      ),
];
