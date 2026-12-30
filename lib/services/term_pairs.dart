/// The user's bilingual glossary: terms with a fixed translation, for one
/// project or for every meeting.
library;

import 'dart:convert';

import '../languages.dart';
import '../projects.dart';
import '../settings.dart';

class TermPair {
  const TermPair({required this.words, this.note = '', this.project});

  /// Language code -> the term in that language; at least two.
  final Map<String, String> words;
  final String note;

  /// Project the pair is for; null: every meeting.
  final String? project;

  String? operator [](String lang) => words[lang];

  Map<String, dynamic> toJson() => {
    // In a fixed order, so the same pair is always the same text.
    'w': {
      for (final c in meetingCodes)
        if (words[c] != null) c: words[c],
    },
    if (note.isNotEmpty) 'n': note,
    if (project != null) 'p': project,
  };

  static TermPair? parse(String json) {
    try {
      final j = jsonDecode(json) as Map;
      final words = {
        for (final e in (j['w'] as Map).entries)
          if ('${e.value}'.trim().isNotEmpty) '${e.key}': '${e.value}'.trim(),
      };
      if (words.length < 2) return null;
      return TermPair(
        words: words,
        note: '${j['n'] ?? ''}',
        project: j['p'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// Whether [o] is about the same term: the same words in one language
  /// both have, in the same place.
  bool sameTerm(TermPair o) =>
      project == o.project &&
      words.entries.any(
        (e) => o.words[e.key]?.toLowerCase() == e.value.toLowerCase(),
      );
}

/// Every pair saved, oldest first.
List<TermPair> savedPairs([Settings? s]) => [
  for (final j in (s ?? Settings.instance).termPairs) ?TermPair.parse(j),
];

Future<void> savePairs(List<TermPair> pairs) => Settings.instance.setTermPairs([
  for (final p in pairs) jsonEncode(p.toJson()),
]);

/// Hands the pairs of project [from] to [to] (null: every meeting), where
/// its meetings go when it is deleted. A term [to] already has is kept as
/// it is there.
Future<void> movePairs(String from, String? to) async {
  final all = savedPairs();
  if (!all.any((p) => p.project == from)) return;
  final out = [
    for (final p in all)
      if (p.project != from) p,
  ];
  for (final p in all.where((p) => p.project == from)) {
    final moved = TermPair(words: p.words, note: p.note, project: to);
    if (!out.any(moved.sameTerm)) out.add(moved);
  }
  await savePairs(out);
}

/// Pairs that hold in a meeting of [project]: its own first, then those of
/// the projects above it, then the shared ones.
List<TermPair> pairsFor(String? project, {ProjectTree? tree}) {
  final all = savedPairs();
  final up = <String?>[];
  final projects = (tree ?? ProjectStore.instance.tree).projects;
  for (var p = project; p != null && !up.contains(p);) {
    up.add(p);
    p = projects[p]?.parentId;
  }
  return [
    for (final p in [...up, null])
      for (final x in all)
        if (x.project == p) x,
  ];
}

/// A table of pairs read from a file.
class PairTable {
  const PairTable(this.columns, this.pairs);

  /// Language of each column, `note`, or null when it is not used.
  final List<String?> columns;
  final List<TermPair> pairs;
}

/// Column titles people write, besides the languages' own names.
const _titles = {
  'vi': ['vi', 'vie', 'việt', 'tiếng việt', 'vietnamese', 'ベトナム語', '越南語'],
  'ja': ['ja', 'jp', 'jpn', 'nhật', 'tiếng nhật', 'japanese', '日本語', '日語'],
  'en': ['en', 'eng', 'anh', 'tiếng anh', 'english', '英語'],
  'ko': ['ko', 'kr', 'hàn', 'tiếng hàn', 'korean', '韓国語', '한국어'],
  'zh': ['zh', 'cn', 'tw', 'trung', 'tiếng trung', 'chinese', '中国語', '中文'],
  'de': ['de', 'đức', 'tiếng đức', 'german', 'ドイツ語', 'deutsch'],
  'fr': ['fr', 'fra', 'pháp', 'tiếng pháp', 'french', 'フランス語'],
  'it': ['it', 'ita', 'ý', 'tiếng ý', 'italian', 'イタリア語'],
  'id': ['id', 'ind', 'tiếng indonesia', 'indonesian', 'インドネシア語'],
  'nl': ['nl', 'nld', 'hà lan', 'tiếng hà lan', 'dutch', 'オランダ語'],
  'pl': ['pl', 'pol', 'ba lan', 'tiếng ba lan', 'polish', 'ポーランド語'],
  'tr': ['tr', 'tur', 'thổ nhĩ kỳ', 'tiếng thổ nhĩ kỳ', 'turkish', 'トルコ語'],
  'sv': ['sv', 'swe', 'thụy điển', 'tiếng thụy điển', 'swedish', 'スウェーデン語'],
  'note': ['note', 'notes', 'ghi chú', 'chú thích', '備考', 'メモ', 'remark'],
};

String? _titleOf(String cell) {
  final c = cell.trim().toLowerCase();
  if (c.isEmpty) return null;
  for (final e in _titles.entries) {
    if (e.value.contains(c)) return e.key;
  }
  for (final l in meetingLanguages) {
    if (c == l.code ||
        c == l.native.toLowerCase() ||
        c == l.spoken.toLowerCase()) {
      return l.code;
    }
  }
  return null;
}

/// The script a column is written in points to its language: kana to
/// Japanese, Hangul to Korean, Vietnamese accents to Vietnamese.
String? _guessLang(List<String> cells, Set<String> taken) {
  final text = cells.join(' ');
  bool has(String re) => RegExp(re, unicode: true).hasMatch(text);
  final guess = has(r'[\p{Script=Hiragana}\p{Script=Katakana}]')
      ? 'ja'
      : has(r'\p{Script=Hangul}')
      ? 'ko'
      : has(r'\p{Script=Thai}')
      ? 'th'
      : has(r'\p{Script=Cyrillic}')
      ? 'ru'
      : has(r'\p{Script=Han}')
      ? 'ja'
      : has('[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]')
      ? 'vi'
      : has(r'\p{Script=Latin}')
      ? 'en'
      : null;
  return taken.contains(guess) ? null : guess;
}

/// Reads rows of cells split by tabs (Excel, TSV) or by commas or
/// semicolons (CSV). A first row of language names says what the columns
/// are; without one they are told by their writing.
PairTable readPairTable(String text, {String? project}) {
  final lines = [
    for (final l in const LineSplitter().convert(text.replaceAll('\ufeff', '')))
      if (l.trim().isNotEmpty) l,
  ];
  if (lines.isEmpty) return const PairTable([], []);
  final sep = lines.any((l) => l.contains('\t'))
      ? '\t'
      : lines.first.contains(';')
      ? ';'
      : ',';
  final rows = [for (final l in lines) _cells(l, sep)];
  final width = rows.fold(0, (n, r) => r.length > n ? r.length : n);
  final titles = [for (final c in rows.first) _titleOf(c)];
  final headed = titles.where((x) => x != null && x != 'note').length >= 2;
  final body = headed ? rows.sublist(1) : rows;
  final columns = <String?>[...titles.take(headed ? titles.length : 0)];
  while (columns.length < width) {
    columns.add(null);
  }
  if (!headed) {
    final taken = <String>{};
    for (var i = 0; i < width; i++) {
      final lang = taken.length < 2
          ? _guessLang([
              for (final r in body)
                if (i < r.length) r[i],
            ], taken)
          : 'note';
      columns[i] = lang;
      if (lang != null) taken.add(lang);
      if (lang == 'note') break;
    }
  }
  final pairs = <TermPair>[];
  for (final r in body) {
    final words = <String, String>{};
    var note = '';
    for (var i = 0; i < r.length; i++) {
      final v = r[i].trim();
      if (v.isEmpty || columns[i] == null) continue;
      if (columns[i] == 'note') {
        note = v;
      } else {
        words[columns[i]!] = v;
      }
    }
    if (words.length < 2) continue;
    final p = TermPair(words: words, note: note, project: project);
    if (!pairs.any(p.sameTerm)) pairs.add(p);
  }
  return PairTable(columns, pairs);
}

/// One line of a CSV file; a cell in quotes may hold the separator.
List<String> _cells(String line, String sep) {
  final out = <String>[];
  final b = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (quoted && i + 1 < line.length && line[i + 1] == '"') {
        b.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (c == sep && !quoted) {
      out.add('$b');
      b.clear();
    } else {
      b.write(c);
    }
  }
  return out..add('$b');
}
