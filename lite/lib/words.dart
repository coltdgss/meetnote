import 'dart:convert';

import 'models.dart';
import 'settings.dart';

/// A wrong spelling the engine keeps writing and what it should be.
class WordFix {
  const WordFix(this.from, this.to);
  final String from;
  final String to;
}

/// The user's own words (names, terms like Tokutei or Ikusei Shuro) and a
/// table of fixes, for all meetings or for one project.
class WordList {
  WordList({List<String>? words, List<WordFix>? fixes})
      : words = words ?? [],
        fixes = fixes ?? [];

  final List<String> words;
  final List<WordFix> fixes;

  bool get isEmpty => words.isEmpty && fixes.isEmpty;

  /// Words and the right side of each fix, without repeats: what the
  /// engines are asked to listen for.
  List<String> get terms {
    final seen = <String>{};
    final out = <String>[];
    for (final w in [...words, ...fixes.map((f) => f.to)]) {
      final k = w.trim();
      if (k.isEmpty || !seen.add(k.toLowerCase())) continue;
      out.add(k);
    }
    return out;
  }

  WordList merge(WordList other) => WordList(
        words: [...words, ...other.words],
        fixes: [...fixes, ...other.fixes],
      );

  Map<String, Object> toJson() => {
        'words': words,
        'fixes': [for (final f in fixes) [f.from, f.to]],
      };

  factory WordList.fromJson(Map<String, dynamic> j) => WordList(
        words: [for (final w in (j['words'] as List? ?? const [])) w as String],
        fixes: [
          for (final f in (j['fixes'] as List? ?? const []))
            WordFix((f as List)[0] as String, f[1] as String),
        ],
      );
}

/// Where the lists are kept: one for all meetings (key '') and one per
/// project name.
class Words {
  static Map<String, WordList> _all = {};

  static Map<String, WordList> decode(String json) {
    if (json.trim().isEmpty) return {};
    try {
      final j = jsonDecode(json) as Map<String, dynamic>;
      return {
        for (final e in j.entries)
          e.key: WordList.fromJson(e.value as Map<String, dynamic>),
      };
    } catch (_) {
      return {};
    }
  }

  static String encode(Map<String, WordList> all) => jsonEncode({
        for (final e in all.entries)
          if (!e.value.isEmpty) e.key: e.value.toJson(),
      });

  static void load() => _all = decode(Settings.wordsJson);

  /// The list for [project]; '' is the one for all meetings.
  static WordList of(String project) => _all[project.trim()] ?? WordList();

  static Future<void> put(String project, WordList w) async {
    _all[project.trim()] = w;
    await Settings.setWordsJson(encode(_all));
  }

  /// Projects that have a list of their own.
  static List<String> projects() =>
      (_all.keys.where((k) => k.isNotEmpty).toList()..sort());

  static WordList forMeeting(Meeting m) =>
      m.project.trim().isEmpty ? of('') : of('').merge(of(m.project));
}

final _cjk = RegExp(r'[぀-ヿ㐀-鿿豈-﫿가-힯]');

/// [find] in [text] as a whole word, ignoring case. Japanese, Chinese and
/// Korean have no spaces between words, so there any match counts.
RegExp _wordPattern(String find) {
  final e = RegExp.escape(find);
  if (_cjk.hasMatch(find)) return RegExp(e, caseSensitive: false, unicode: true);
  return RegExp(
    '(?<![\\p{L}\\p{N}])$e(?![\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  );
}

/// Applies the fixes (longest first), then writes each listed word with the
/// user's own spelling and capitals ("tokutei" becomes "Tokutei").
String applyWords(String text, WordList w) {
  var out = text;
  final fixes = [...w.fixes.where((f) => f.from.trim().isNotEmpty)]
    ..sort((a, b) => b.from.length.compareTo(a.from.length));
  for (final f in fixes) {
    out = out.replaceAll(_wordPattern(f.from.trim()), f.to.trim());
  }
  for (final word in w.terms) {
    if (_cjk.hasMatch(word)) continue;
    out = out.replaceAll(_wordPattern(word), word);
  }
  return out;
}

/// The transcript with [w] applied, and how many lines changed. The lines
/// passed in are left as they were.
(List<Segment>, int) applyWordsTo(List<Segment> segs, WordList w) {
  var changed = 0;
  final out = <Segment>[];
  for (final s in segs) {
    final text = w.isEmpty ? s.text : applyWords(s.text, w);
    if (text != s.text) changed++;
    out.add(Segment(
      start: s.start,
      end: s.end,
      text: text,
      speaker: s.speaker,
      lang: s.lang,
    ));
  }
  return (out, changed);
}

/// A capital at the start of a line. The Vietnamese pack writes only in
/// capitals, so its words are lowered first and each line starts with this.
String capFirst(String text) {
  final x = text.trimLeft();
  if (x.isEmpty) return x;
  return x[0].toUpperCase() + x.substring(1);
}

final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// What a hand edit of one line changed, as a fix to offer for the
/// dictionary: the words before and after, widened to whole words outside
/// Japanese, Chinese and Korean. Null when the edit only added or removed
/// text, or changed too much to be one word or name.
WordFix? fixFromEdit(String before, String after) {
  if (before == after) return null;
  var pre = 0;
  final maxPre = before.length < after.length ? before.length : after.length;
  while (pre < maxPre && before[pre] == after[pre]) {
    pre++;
  }
  var suf = 0;
  while (suf < before.length - pre &&
      suf < after.length - pre &&
      before[before.length - 1 - suf] == after[after.length - 1 - suf]) {
    suf++;
  }
  var a = before.substring(pre, before.length - suf);
  var b = after.substring(pre, after.length - suf);
  // Only added or only removed: nothing was misheard.
  if (a.trim().isEmpty || b.trim().isEmpty) return null;
  if (!_cjk.hasMatch(a) && !_cjk.hasMatch(b)) {
    // Out to the edges of the words the change touches.
    while (pre > 0 && _wordChar.hasMatch(before[pre - 1])) {
      pre--;
    }
    while (suf > 0 && _wordChar.hasMatch(before[before.length - suf])) {
      suf--;
    }
    a = before.substring(pre, before.length - suf);
    b = after.substring(pre, after.length - suf);
  }
  a = a.trim();
  b = b.trim();
  if (a.isEmpty || b.isEmpty || a == b) return null;
  if (a.length > 40 || b.length > 40) return null;
  if (a.split(RegExp(r'\s+')).length > 4 || b.split(RegExp(r'\s+')).length > 4) {
    return null;
  }
  return WordFix(a, b);
}

/// [w] with [fix] added: a change of capitals only becomes a word to keep
/// as written, anything else a fix. Nothing is added twice.
WordList withFix(WordList w, WordFix fix) {
  if (fix.from.toLowerCase() == fix.to.toLowerCase()) {
    if (w.words.any((x) => x == fix.to)) return w;
    return WordList(words: [...w.words, fix.to], fixes: w.fixes);
  }
  final rest = w.fixes.where((f) => f.from.toLowerCase() != fix.from.toLowerCase());
  return WordList(words: w.words, fixes: [...rest, fix]);
}
