/// Keeps the meaning in a machine translation that goes through English:
/// words that only hold the speaker's place are left out, glossary terms and
/// names are carried across untouched, and what still looks wrong is marked.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'tell_language.dart';
import 'term_pairs.dart';
import 'translator.dart';

/// Below this likeness between a line and its translation turned back, the
/// meaning has probably drifted. Set on 26 translations by ML Kit (vi, ja,
/// en): 9 of the 11 wrong ones fell below it, and 1 of the 15 good ones.
const sameMeaning = .45;

final _kana = RegExp(
  r'[\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);
final _han = RegExp(r'\p{Script=Han}', unicode: true);
final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
final _vietnamese = RegExp(
  '[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]',
  caseSensitive: false,
);

final _letters = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Scripts one or two languages are written in.
final _scripts = {
  for (final (name, langs) in const [
    ('Hangul', ['ko']),
    ('Thai', ['th']),
    ('Devanagari', ['hi']),
    ('Bengali', ['bn']),
    ('Arabic', ['ar', 'fa']),
    ('Hebrew', ['he']),
    ('Cyrillic', ['ru', 'uk']),
  ])
    RegExp('\\p{Script=$name}', unicode: true): langs,
};

const _otherScript = {
  ...{'ja', 'zh', 'ko', 'th', 'hi', 'bn'},
  ...{'ar', 'fa', 'he', 'ru', 'uk'},
};

/// Which of [langs] [text] is surely written in, by its letters or, where
/// two share them, its most common words. Null when in doubt: a name alone,
/// a few letters, a mix.
String? writtenIn(String text, List<String> langs) {
  int count(RegExp r) => r.allMatches(text).length;
  final latin = count(_latin);
  final kana = count(_kana), han = count(_han);
  final own = <String, int>{
    if (kana > 0) 'ja': kana + han,
    if (kana == 0 && han > 0)
      for (final l in const ['ja', 'zh'])
        if (langs.contains(l)) l: han,
    for (final e in _scripts.entries)
      if (count(e.key) case final n when n > 0)
        for (final l in e.value) l: n,
  };
  final here = [
    for (final l in langs)
      if (own.containsKey(l)) l,
  ];
  if (own.isNotEmpty) {
    // A name in other letters does not make a line another language.
    if (here.length == 1 && own[here.single]! >= math.max(2, latin / 2)) {
      return here.single;
    }
    if (own.values.reduce(math.max) * 4 > latin) return null;
  }
  if (count(_vietnamese) > 0 && langs.contains('vi')) return 'vi';
  final sure = tellLanguage(text);
  final best = [
    for (final l in langs)
      if (!_otherScript.contains(l) && (sure[l] ?? 0) >= .4) l,
  ]..sort((a, b) => sure[b]!.compareTo(sure[a]!));
  if (best.isEmpty) return null;
  if (best.length > 1 && sure[best[1]]! > sure[best[0]]! / 2) return null;
  return best.first;
}

/// Which of [langs] a line is in: told by its writing where that is enough,
/// else asked of [engine]. Null when it cannot be told.
Future<String?> lineLang(
  String text,
  List<String> langs,
  TranslateEngine engine,
) async {
  if (langs.isEmpty) return null;
  if (langs.length == 1) return langs.single;
  final List<String> may;
  if (_kana.hasMatch(text)) {
    may = ['ja'];
  } else if (_han.hasMatch(text)) {
    may = ['ja', 'zh'];
  } else {
    final script = [
      for (final e in _scripts.entries)
        if (e.key.hasMatch(text)) ...e.value,
    ];
    if (script.isNotEmpty) {
      may = script;
    } else if (!_latin.hasMatch(text)) {
      // Only numbers or signs: nothing to translate.
      return null;
    } else if (_vietnamese.hasMatch(text) && langs.contains('vi')) {
      return 'vi';
    } else {
      may = [
        for (final l in langs)
          if (!_otherScript.contains(l)) l,
      ];
    }
  }
  final left = [
    for (final l in langs)
      if (may.contains(l)) l,
  ];
  if (left.length < 2) return left.firstOrNull;
  try {
    final sure = await engine.identify(text);
    left.sort((a, b) => (sure[b] ?? 0).compareTo(sure[a] ?? 0));
  } catch (e) {
    debugPrint('language not told: $e');
  }
  return left.first;
}

/// Sounds people make while thinking. Only what never carries meaning.
const _fillers = {
  'vi': r'ừm+|ờm+|ờ+|ừ+ thì|à+ thì|ơ+',
  'ja': r'え[ーっ]*と[ーぉ]*|えー+|あのー+|あの(?=[、,])|そのー+|うー*ん(?=[、,])|まあ?(?=[、,])|んー+',
  'en': r'u+h+m*|u+m+|e+r+m*|hm+',
  'ko': r'음+|어+(?=[,.…])|그+(?=[,…])',
  'zh': r'嗯+|呃+|那個(?=[，,、])|那个(?=[，,、])',
  'de': r'ä+h+m*|hm+',
};
final _fillerRe = {
  for (final e in _fillers.entries)
    e.key: RegExp(
      '(?<![\\p{L}\\p{M}])(?:${e.value})(?![\\p{L}\\p{M}])[\\s、,，…]*',
      unicode: true,
      caseSensitive: false,
    ),
};

/// Japanese and Chinese have no spaces: the end of a filler shows by itself.
final _fillerNoSpace = {
  for (final l in const ['ja', 'zh'])
    l: RegExp('(?<=^|[、。，,\\s])(?:${_fillers[l]})[\\s、,，…]*', unicode: true),
};

/// The same word three times or more is a stutter.
final _stutter = RegExp(
  r'(?<![\p{L}\p{M}])([\p{L}\p{M}]+)(?:[\s,]+\1(?![\p{L}\p{M}])){2,}',
  unicode: true,
  caseSensitive: false,
);

/// [text] without fillers and stutter; as it was when nothing else is left.
String withoutFillers(String text, String lang) {
  final re = _fillerNoSpace[lang] ?? _fillerRe[lang];
  var s = re == null ? text : text.replaceAll(re, '');
  s = s.replaceAllMapped(_stutter, (m) => m[1]!).trim();
  if (!_letters.hasMatch(s)) return text.trim();
  return s;
}

/// Finds [term] in a text as a whole word; in writing without spaces,
/// anywhere.
RegExp termRe(String term, {bool caseSensitive = false}) {
  final word = RegExp.escape(term.trim()).replaceAll(' ', r'\s+');
  String edge(String c, String re) =>
      RegExp(
        r'[\p{Script=Latin}\p{Script=Cyrillic}\p{N}]',
        unicode: true,
      ).hasMatch(c)
      ? re
      : '';
  final t = term.trim();
  if (t.isEmpty) return RegExp(r'(?!)');
  const inWord = r'[\p{Script=Latin}\p{Script=Cyrillic}\p{M}\p{N}]';
  return RegExp(
    '${edge(t[0], '(?<!$inWord)')}$word${edge(t[t.length - 1], '(?!$inWord)')}',
    unicode: true,
    caseSensitive: caseSensitive,
  );
}

/// What must come through a translation, longest first as a term may hold a
/// shorter one: glossary terms with the words to use, and names, which stay
/// as they are.
List<(RegExp, String)> _fixed(
  String from,
  String to,
  List<TermPair> terms,
  List<String> names,
) {
  const han = {'ja', 'zh'};
  final out = <String, (RegExp, String)>{};
  for (final p in terms) {
    final a = p[from], b = p[to];
    if (a != null && b != null) out.putIfAbsent(a, () => (termRe(a), b));
  }
  for (final n in _names(names)) {
    // A name is only of use in letters the reader knows.
    if (_latin.hasMatch(n) || (han.contains(from) && han.contains(to))) {
      out.putIfAbsent(n, () => (termRe(n, caseSensitive: true), n));
    }
  }
  return [
    for (final w
        in out.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
      out[w]!,
  ];
}

/// The names that can be told from ordinary words: short ones in Latin
/// letters cannot (Anh, An, Chi).
Iterable<String> _names(List<String> names) => names
    .map((n) => n.trim())
    .where((n) => n.length > (_latin.hasMatch(n) ? 3 : 1));

/// Where the key words of [text] stand: terms, names and numbers.
List<(int, int)> keyWords(
  String text,
  String lang,
  List<TermPair> terms,
  List<String> names,
) {
  final found = <(int, int)>[];
  void add(RegExp re) {
    for (final m in re.allMatches(text)) {
      if (m.end > m.start &&
          !found.any((f) => m.start < f.$2 && f.$1 < m.end)) {
        found.add((m.start, m.end));
      }
    }
  }

  final words = [for (final p in terms) ?p[lang]]
    ..sort((a, b) => b.length.compareTo(a.length));
  words.map(termRe).forEach(add);
  for (final n in _names(names)) {
    add(termRe(n, caseSensitive: true));
  }
  add(_number);
  return found..sort((a, b) => a.$1.compareTo(b.$1));
}

final _number = RegExp(r'\d+(?:[.,/:\-]\d+)*%?');

const _scale = {
  'nghìn': 1e3, 'ngàn': 1e3, 'triệu': 1e6, 'tỷ': 1e9, 'tỉ': 1e9, //
  'thousand': 1e3, 'million': 1e6, 'billion': 1e9,
  '千': 1e3, '万': 1e4, '萬': 1e4, '億': 1e8, '亿': 1e8,
  '천': 1e3, '만': 1e4, '억': 1e8,
  'tausend': 1e3, 'millionen': 1e6, 'milliarden': 1e9,
};
final _scaled = RegExp(
  '(\\d+(?:[.,]\\d+)*)\\s*(${_scale.keys.join('|')})?',
  caseSensitive: false,
);

/// The numbers in [text] by their value, so 2,5 triệu and 250万 are equal.
List<(String, double)> numbersIn(String text, String lang) => [
  for (final m in _scaled.allMatches(text))
    (m[0]!.trim(), _value(m[1]!, lang) * (_scale[m[2]?.toLowerCase()] ?? 1)),
];

double _value(String digits, String lang) {
  // Groups of three after a point or comma are thousands. Which sign it is
  // depends on the language when there is only one group.
  final groups = RegExp(r'^\d{1,3}(?:([.,])\d{3})(?:\1\d{3})*$');
  final m = groups.firstMatch(digits);
  if (m != null) {
    final many = m[1]!.allMatches(digits).length > 1;
    final comma = const {'en', 'ja', 'zh', 'ko', 'th', 'hi'}.contains(lang);
    if (many || (m[1] == ',') == comma) {
      return double.parse(digits.replaceAll(RegExp('[.,]'), ''));
    }
  }
  return double.tryParse(digits.replaceAll(',', '.')) ?? double.nan;
}

/// Numbers of [source] that [translation] does not have. Up to twelve they
/// are often written as a word (three, March), so those are not missed.
List<String> lostNumbers(
  String source,
  String from,
  String translation,
  String to,
) {
  final there = [for (final n in numbersIn(translation, to)) n.$2];
  return [
    for (final (text, value) in numbersIn(source, from))
      if ((value > 12 || value % 1 != 0) &&
          !there.any((v) => (v - value).abs() <= value * 1e-6))
        text,
  ];
}

/// How alike two texts in one language are, from 0 to 1: the pairs of
/// letters they share.
double likeness(String a, String b) {
  Map<String, int> pairs(String s) {
    final c = s
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '')
        .split('');
    final out = <String, int>{};
    for (var i = 0; i + 1 < c.length; i++) {
      out.update('${c[i]}${c[i + 1]}', (n) => n + 1, ifAbsent: () => 1);
    }
    return out;
  }

  final x = pairs(a), y = pairs(b);
  final total =
      x.values.fold(0, (n, v) => n + v) + y.values.fold(0, (n, v) => n + v);
  if (total == 0) return 1;
  var both = 0;
  for (final e in x.entries) {
    both += math.min(e.value, y[e.key] ?? 0);
  }
  return 2 * both / total;
}

class KeptTranslation {
  const KeptTranslation(this.text, {this.doubt = false, this.like = 1});
  final String text;

  /// A key word was lost or the meaning seems to have drifted.
  final bool doubt;

  /// How much of the line was still there when turned back, 0 to 1.
  final double like;
}

/// Translates [text] and keeps its key words. Terms go through as marks the
/// translator leaves alone; when it drops one, the plain translation is used
/// and the lost words are added behind it, so the reader still has them.
Future<KeptTranslation> translateKeeping(
  TranslateEngine engine,
  String text,
  String from,
  String to, {
  List<TermPair> terms = const [],
  List<String> names = const [],
  List<String> before = const [],
}) async {
  final clean = withoutFillers(text, from);
  if (clean.isEmpty) return const KeptTranslation('');
  if (engine.understands) {
    return _translateIn(engine, clean, from, to, terms, names, before);
  }
  final spaced = !const {'ja', 'zh', 'ko', 'th'}.contains(from);
  // Everything goes through English: English words can go in as they are, and
  // help the rest of the sentence more than a mark.
  final toEnglish = to == 'en';
  final used = <String>[];
  var marked = clean;
  for (final (re, word) in _fixed(from, to, terms, names)) {
    if (used.length > 9) break;
    if (!re.hasMatch(marked)) continue;
    // Set apart by spaces where words are not, or it sticks to the next one.
    final mark = toEnglish ? word : _mark(used.length);
    marked = marked.replaceAll(re, spaced ? mark : ' $mark ');
    used.add(word);
  }

  /// [asked] and [got] are what went through the translator, with marks.
  Future<KeptTranslation> check(String asked, String got) async {
    final out = _unmark(got, used, to);
    final lost = [
      for (final w in used)
        if (!termRe(w).hasMatch(out)) w,
      ...lostNumbers(clean, from, out, to),
    ];
    // Turned back, the line should still say about the same. The marks are
    // left in: the words of the glossary would come back as others.
    var like = 1.0;
    try {
      like = likeness(asked, await engine.translate(got, to, from));
    } catch (e) {
      debugPrint('not checked: $e');
    }
    return KeptTranslation(
      lost.isEmpty ? out : '$out [${lost.toSet().join(' · ')}]',
      doubt: lost.isNotEmpty || like < sameMeaning,
      like: like,
    );
  }

  KeptTranslation? kept;
  if (used.isNotEmpty) {
    // Nothing but terms: they are the whole translation.
    if (!_letters.hasMatch(_unmark(marked, List.filled(used.length, ''), to))) {
      return KeptTranslation(_unmark(marked, used, to).trim());
    }
    final got = (await engine.translate(marked.trim(), from, to)).trim();
    final all = toEnglish
        ? used.every((w) => termRe(w).hasMatch(got))
        : _marksKept(marked, got, used.length);
    if (all) kept = await check(marked, got);
    if (kept != null && !kept.doubt) return kept;
  }
  final plain = (await engine.translate(clean, from, to)).trim();
  if (plain.isEmpty) return kept ?? const KeptTranslation('');
  final other = await check(clean, plain);
  // The marks can upset the rest of the sentence.
  return kept != null && kept.like >= other.like ? kept : other;
}

/// [translateKeeping] for a model that is told the terms and what was said
/// before. It needs no marks, and translating back would take as long as the
/// translation itself: what can be checked by reading is checked.
Future<KeptTranslation> _translateIn(
  TranslateEngine engine,
  String clean,
  String from,
  String to,
  List<TermPair> terms,
  List<String> names,
  List<String> before,
) async {
  final words = <(String, String)>[];
  for (final (re, word) in _fixed(from, to, terms, names)) {
    if (words.length > 9) break;
    if (re.firstMatch(clean) case final m?) words.add((m[0]!, word));
  }
  List<String> lostIn(String out) => {
    for (final (_, w) in words)
      if (!termRe(w).hasMatch(out)) w,
    ...lostNumbers(clean, from, out, to),
  }.toList();

  Future<String> ask(List<String> before) async => (await engine.translateIn(
    clean,
    from,
    to,
    words: words,
    before: before,
  )).trim();

  var out = await ask(before);
  var lost = lostIn(out);
  // The lines before can draw attention away from this one.
  if (before.isNotEmpty && (out.isEmpty || lost.isNotEmpty)) {
    final alone = await ask(const []);
    final less = lostIn(alone);
    if (alone.isNotEmpty && (out.isEmpty || less.length < lost.length)) {
      out = alone;
      lost = less;
    }
  }
  if (out.isEmpty) return const KeptTranslation('');
  return KeptTranslation(
    lost.isEmpty ? out : '$out [${lost.join(' · ')}]',
    doubt: lost.isNotEmpty,
  );
}

/// Letters and a digit, tried on ML Kit next to other marks. Between
/// languages other than English it came back whole in 10 of 11 lines, as did
/// [0]; #0, T0T and made-up names did worse.
String _mark(int i) => 'X${i}Z';

RegExp _markRe(int i) => RegExp('[xXＸ]\\s?$i\\s?[zZＺ]');

/// Whether each of the [n] marks of [asked] is in [got], as often.
bool _marksKept(String asked, String got, int n) =>
    [for (var i = 0; i < n; i++) _markRe(i)]
        .every((m) => m.allMatches(got).length == m.allMatches(asked).length);

/// [text] with the terms back in place of their marks, if it has any.
/// Japanese and Chinese are written without the spaces around them.
String _unmark(String text, List<String> words, String to) {
  final close = const {'ja', 'zh'}.contains(to);
  final before = close ? r'(?:(?<![\p{Script=Latin}\p{N}])\s+)?' : '';
  final after = close ? r'(?:\s+(?![\p{Script=Latin}\p{N}]))?' : '';
  var s = text;
  for (final (i, w) in words.indexed) {
    s = s.replaceAll(
      RegExp('$before${_markRe(i).pattern}$after', unicode: true),
      w,
    );
  }
  return s;
}
