/// Offline Japanese-Vietnamese dictionary built from open data by
/// tool/build_dict.py: JMdict (EDRDG, CC BY-SA 4.0), Vietnamese Wiktionary
/// (CC BY-SA), Unihan Han-Viet readings (Unicode License) and Tatoeba
/// example sentences (CC BY 2.0 FR).
///
/// The SQLite file ships inside the APK as an asset and is copied to the
/// app's storage on first use. A build without the asset simply has no
/// dictionary; nothing else in the app depends on it.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// One Japanese word.
class DictEntry {
  DictEntry({
    required this.id,
    required this.kanji,
    required this.kana,
    this.common = false,
    this.pos = '',
    this.en = const [],
    this.vi = const [],
    this.hanViet = '',
  });

  final int id;
  final List<String> kanji;
  final List<String> kana;
  final bool common;
  final String pos;

  /// English meanings from JMdict, one item per sense.
  final List<String> en;

  /// Vietnamese meanings from Wiktionary, one item per sense.
  final List<String> vi;

  /// Han-Viet reading of the main written form, e.g. 会議 -> hội nghị.
  String hanViet;

  String get headword => kanji.isNotEmpty ? kanji.first : kana.first;
  String get reading => kanji.isNotEmpty && kana.isNotEmpty ? kana.first : '';
}

/// One Vietnamese word, with Japanese translations when Wiktionary has them.
class ViEntry {
  ViEntry({
    required this.word,
    this.pos = '',
    this.gloss = const [],
    this.ja = const [],
  });
  final String word;
  final String pos;
  final List<String> gloss;
  final List<String> ja;
}

/// A dictionary word found inside a piece of text.
class FoundWord {
  FoundWord(this.text, {this.ja = const [], this.vi});
  final String text;
  final List<DictEntry> ja;
  final ViEntry? vi;
}

/// Where the dictionary data comes from: SQLite in the app, a fake in tests.
abstract class DictSource {
  Future<Map<String, List<DictEntry>>> jaByKeys(Set<String> keys);
  Future<Map<String, ViEntry>> viByKeys(Set<String> lowerKeys);
  Future<Map<String, String>> hanReadings(Set<String> chars);

  /// Common words by Hepburn romaji without long-vowel marks (kaigi).
  Future<Map<String, List<DictEntry>>> jaByRomaji(Set<String> romaji);
  Future<List<DictEntry>> searchJa(String query, {int limit = 30});
  Future<List<ViEntry>> searchVi(String query, {int limit = 20});
  Future<List<(String, String)>> examples(String word, {int limit = 3});
  Future<Map<String, String>> meta();
}

final _han = RegExp(r'[㐀-鿿豈-﫿]');
final _jaChar = RegExp(r'[぀-ヿ㐀-鿿豈-﫿ｦ-ﾟ々ー]');
final _hiraganaOnly = RegExp(r'^[぀-ゟ]+$');
final _viSyllable = RegExp(r'[\p{L}\p{N}]+', unicode: true);

bool hasJapanese(String s) => _jaChar.hasMatch(s);

/// Han-Viet reading of a word written only in kanji, else ''.
String hanVietOf(String word, Map<String, String> readings) {
  if (word.isEmpty) return '';
  final out = <String>[];
  for (final r in word.runes) {
    final c = String.fromCharCode(r);
    if (c == '々' && out.isNotEmpty) {
      out.add(out.last);
      continue;
    }
    final hv = readings[c];
    if (!_han.hasMatch(c) || hv == null) return '';
    out.add(hv);
  }
  return out.join(' ');
}

/// The runs of Japanese characters in [text], with their offsets.
List<(int, String)> japaneseRuns(String text) {
  final out = <(int, String)>[];
  final b = StringBuffer();
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (_jaChar.hasMatch(c)) {
      if (b.isEmpty) start = i;
      b.write(c);
    } else if (b.isNotEmpty) {
      out.add((start, b.toString()));
      b.clear();
    }
  }
  if (b.isNotEmpty) out.add((start, b.toString()));
  return out;
}

/// Every substring of the Japanese runs up to [maxLen] characters: the keys
/// to look up in one query before matching.
Set<String> japaneseCandidates(String text, {int maxLen = 12}) {
  final out = <String>{};
  for (final (_, run) in japaneseRuns(text)) {
    for (var i = 0; i < run.length; i++) {
      for (var n = 1; n <= maxLen && i + n <= run.length; n++) {
        out.add(run.substring(i, i + n));
      }
    }
  }
  return out;
}

/// Splits each Japanese run into the longest known words, left to right.
/// Short hiragana-only matches (particles such as は, が, です) are skipped.
List<String> longestMatches(String text, Set<String> known, {int maxLen = 12}) {
  final out = <String>[];
  for (final (_, run) in japaneseRuns(text)) {
    var i = 0;
    while (i < run.length) {
      String? hit;
      for (
        var n = maxLen < run.length - i ? maxLen : run.length - i;
        n >= 1;
        n--
      ) {
        final w = run.substring(i, i + n);
        if (known.contains(w)) {
          hit = w;
          break;
        }
      }
      if (hit == null) {
        i++;
        continue;
      }
      i += hit.length;
      if (_hiraganaOnly.hasMatch(hit) && hit.length <= 3) continue;
      out.add(hit);
    }
  }
  return out;
}

/// Vietnamese word candidates: runs of 1 to [maxWords] syllables, lowercased.
List<List<String>> _viSyllableRuns(String text) {
  final runs = <List<String>>[];
  // Punctuation ends a run so phrases never cross sentence parts.
  for (final part in text.split(RegExp(r'[.,;:!?()\[\]"“”。、！？]'))) {
    final syl = [
      for (final m in _viSyllable.allMatches(part))
        if (!hasJapanese(m[0]!)) m[0]!.toLowerCase(),
    ];
    if (syl.isNotEmpty) runs.add(syl);
  }
  return runs;
}

Set<String> vietnameseCandidates(String text, {int maxWords = 4}) {
  final out = <String>{};
  for (final syl in _viSyllableRuns(text)) {
    for (var i = 0; i < syl.length; i++) {
      for (var n = 1; n <= maxWords && i + n <= syl.length; n++) {
        out.add(syl.sublist(i, i + n).join(' '));
      }
    }
  }
  return out;
}

/// Longest Vietnamese words found, left to right (lowercase).
List<String> vietnameseMatches(
  String text,
  Set<String> known, {
  int maxWords = 4,
}) {
  final out = <String>[];
  for (final syl in _viSyllableRuns(text)) {
    var i = 0;
    while (i < syl.length) {
      var step = 1;
      for (
        var n = maxWords < syl.length - i ? maxWords : syl.length - i;
        n >= 1;
        n--
      ) {
        final w = syl.sublist(i, i + n).join(' ');
        if (known.contains(w)) {
          out.add(w);
          step = n;
          break;
        }
      }
      i += step;
    }
  }
  return out;
}

/// Katakana to hiragana, so readings compare the same way.
String toHiragana(String s) => String.fromCharCodes(
  s.runes.map((r) => r >= 0x30a1 && r <= 0x30f6 ? r - 0x60 : r),
);

final _kanaOnly = RegExp(r'^[\u3040-\u30ffー]+$');

/// A piece of Japanese text with every way it can be read (in hiragana).
/// Empty readings mean a character the dictionary does not know.
typedef ReadingToken = ({String text, Set<String> readings});

/// Splits a Japanese run into the longest dictionary words (particles
/// included) and single characters, each with its possible readings.
List<ReadingToken> readingTokens(
  String run,
  Map<String, List<DictEntry>> known, {
  int maxLen = 8,
}) {
  final out = <ReadingToken>[];
  var i = 0;
  while (i < run.length) {
    String? hit;
    for (
      var n = maxLen < run.length - i ? maxLen : run.length - i;
      n >= 1;
      n--
    ) {
      final w = run.substring(i, i + n);
      if (known.containsKey(w)) {
        hit = w;
        break;
      }
    }
    if (hit != null) {
      final readings = <String>{
        if (_kanaOnly.hasMatch(hit)) toHiragana(hit),
        for (final e in known[hit]!)
          if (!e.kana.contains(hit)) ...e.kana.take(3).map(toHiragana),
      };
      out.add((text: hit, readings: readings.take(4).toSet()));
      i += hit.length;
    } else {
      final c = run[i];
      out.add((
        text: c,
        readings: _kanaOnly.hasMatch(c) ? {toHiragana(c)} : <String>{},
      ));
      i++;
    }
  }
  return out;
}

/// Spans of [tokens] that are read exactly like a known term but written
/// differently: kana instead of kanji, or a homophone written with other
/// kanji (機関 / 期間). [byReading] maps a hiragana reading to its term.
List<({String wrong, String right})> soundAlikes(
  List<ReadingToken> tokens,
  Map<String, String> byReading, {
  int maxWords = 5,
}) {
  final out = <({String wrong, String right})>[];
  var s = 0;
  while (s < tokens.length) {
    var step = 1;
    var combos = <String>{''};
    final text = StringBuffer();
    for (var n = 1; n <= maxWords && s + n <= tokens.length; n++) {
      final t = tokens[s + n - 1];
      if (t.readings.isEmpty) break;
      text.write(t.text);
      combos = {
        for (final a in combos)
          for (final b in t.readings) a + b,
      }.take(32).toSet();
      final match = combos.where(byReading.containsKey).firstOrNull;
      if (match != null) {
        final right = byReading[match]!;
        final wrong = text.toString();
        if (wrong != right) out.add((wrong: wrong, right: right));
        step = n;
        break;
      }
    }
    s += step;
  }
  return out;
}

/// Runs of kanji the dictionary does not know: usually names, sometimes
/// misheard words.
List<String> unknownKanji(List<ReadingToken> tokens) {
  final out = <String>[];
  final b = StringBuffer();
  for (final t in [
    ...tokens,
    (text: '', readings: {'-'}),
  ]) {
    if (t.readings.isEmpty && _han.hasMatch(t.text)) {
      b.write(t.text);
    } else if (b.isNotEmpty) {
      out.add(b.toString());
      b.clear();
    }
  }
  return out;
}

final _latinWord = RegExp(
  r'(?<![\p{L}\p{N}])[a-zA-Z]{5,}(?![\p{L}\p{N}])',
  unicode: true,
);

/// Words in plain Latin letters that could be romanized Japanese.
Set<String> latinWords(String text) => {
  for (final m in _latinWord.allMatches(text)) m[0]!.toLowerCase(),
};

/// One line per term for the analysis prompt.
String dictNoteLine(String term, DictEntry e) {
  final b = StringBuffer('- $term');
  if (e.headword != term) b.write(' (${e.headword})');
  if (e.reading.isNotEmpty && e.reading != term) b.write(' 【${e.reading}】');
  if (e.hanViet.isNotEmpty) b.write(' Hán Việt: ${e.hanViet}');
  final parts = <String>[
    if (e.vi.isNotEmpty) 'vi: ${e.vi.take(2).join(' / ')}',
    if (e.en.isNotEmpty) 'en: ${e.en.take(2).join(' / ')}',
  ];
  if (parts.isNotEmpty) b.write(' — ${parts.join('; ')}');
  return b.toString();
}

String dictNotesBlock(List<String> lines) {
  if (lines.isEmpty) return '';
  return 'Dictionary notes for terms in this meeting (JMdict, Vietnamese '
      'Wiktionary, Unihan). Use them to understand Japanese terms and to '
      'translate them consistently; the transcript stays the source of '
      'truth and these notes are not part of the meeting:\n'
      '${lines.join('\n')}\n';
}

DictEntry? bestEntry(List<DictEntry>? list) {
  if (list == null || list.isEmpty) return null;
  return list.firstWhere((e) => e.common, orElse: () => list.first);
}

/// The dictionary the app uses. Every method answers empty when no
/// dictionary is installed.
class Dictionary {
  Dictionary(this._open);

  static final Dictionary instance = Dictionary(_openAsset);

  final Future<DictSource?> Function() _open;
  Future<DictSource?>? _source;

  Future<DictSource?> source() => _source ??= _open().catchError((Object e) {
    debugPrint('dictionary unavailable: $e');
    return null;
  });

  Future<bool> get available async => await source() != null;

  Future<void> _fillHanViet(DictSource src, Iterable<DictEntry> entries) async {
    final chars = <String>{
      for (final e in entries)
        for (final r in e.headword.runes) String.fromCharCode(r),
    };
    if (chars.isEmpty) return;
    final readings = await src.hanReadings(chars);
    for (final e in entries) {
      e.hanViet = hanVietOf(e.headword, readings);
    }
  }

  /// Exact matches first, then words starting with [query]; for text in
  /// Latin letters, Vietnamese words and Japanese words with that meaning.
  Future<({List<DictEntry> ja, List<ViEntry> vi})> search(String query) async {
    final q = query.trim();
    final src = await source();
    if (src == null || q.isEmpty) return (ja: <DictEntry>[], vi: <ViEntry>[]);
    final ja = await src.searchJa(q);
    final vi = hasJapanese(q) ? <ViEntry>[] : await src.searchVi(q);
    await _fillHanViet(src, ja);
    return (ja: ja, vi: vi);
  }

  /// The Japanese and Vietnamese words in a transcript line, in order.
  Future<List<FoundWord>> wordsIn(String text) async {
    final src = await source();
    if (src == null) return [];
    final ja = await src.jaByKeys(japaneseCandidates(text));
    final vi = await src.viByKeys(vietnameseCandidates(text));
    final out = <FoundWord>[];
    final seen = <String>{};
    for (final w in longestMatches(text, ja.keys.toSet())) {
      if (seen.add(w)) out.add(FoundWord(w, ja: ja[w]!));
    }
    for (final w in vietnameseMatches(text, vi.keys.toSet())) {
      final e = vi[w]!;
      // Single syllables are too common to be worth showing unless
      // Wiktionary gives a Japanese translation.
      if (!w.contains(' ') && e.ja.isEmpty) continue;
      if (seen.add(w)) out.add(FoundWord(e.word, vi: e));
    }
    for (final h in (await _romajiHits(src, text)).entries) {
      if (seen.add(h.key)) out.add(FoundWord(h.key, ja: [h.value]));
    }
    await _fillHanViet(src, out.expand((f) => f.ja));
    return out;
  }

  /// Japanese words that speech recognition wrote in Latin letters
  /// ("kaizen"), skipping words that are Vietnamese.
  Future<Map<String, DictEntry>> _romajiHits(
    DictSource src,
    String text,
  ) async {
    final words = latinWords(text);
    if (words.isEmpty) return {};
    final vi = await src.viByKeys(words);
    final Map<String, List<DictEntry>> ja;
    try {
      ja = await src.jaByRomaji(words.difference(vi.keys.toSet()));
    } catch (e) {
      return {}; // Older dictionary file without the romaji table.
    }
    return {for (final e in ja.entries) e.key: ?bestEntry(e.value)};
  }

  /// Hints for the term pass, computed from the dictionary alone: words
  /// read like a known term but written differently, Japanese written in
  /// Latin letters, and kanji the dictionary does not know. Lines are
  /// numbered like the transcript (#1 is the first line).
  Future<String> transcriptHints(
    List<String> lines,
    Iterable<String> knownTerms, {
    int max = 40,
  }) async {
    final src = await source();
    if (src == null) return '';
    final terms = {
      for (final t in knownTerms)
        if (hasJapanese(t.trim())) t.trim(),
    };
    final termEntries = await src.jaByKeys(terms);
    final byReading = <String, String>{};
    for (final t in terms) {
      final readings = _kanaOnly.hasMatch(t)
          ? {toHiragana(t)}
          : {
              for (final e in termEntries[t] ?? const <DictEntry>[])
                ...e.kana.map(toHiragana),
            };
      for (final r in readings) {
        if (r.runes.length >= 3) byReading.putIfAbsent(r, () => t);
      }
    }
    final known = await src.jaByKeys(
      japaneseCandidates(lines.join('\n'), maxLen: 8),
    );
    final sound = <String>[], unknown = <String>[], latin = <String>[];
    final seenUnknown = <String>{};
    for (var i = 0; i < lines.length; i++) {
      for (final (_, run) in japaneseRuns(lines[i])) {
        final tokens = readingTokens(run, known);
        for (final h in soundAlikes(tokens, byReading)) {
          final reading = byReading.entries
              .firstWhere((e) => e.value == h.right)
              .key;
          sound.add(
            '- #${i + 1} "${h.wrong}" is read like ${h.right} ($reading)',
          );
        }
        final u = unknownKanji(tokens).where(seenUnknown.add).toList();
        if (u.isNotEmpty) unknown.add('- #${i + 1} ${u.join(', ')}');
      }
      final hits = await _romajiHits(src, lines[i]);
      if (hits.isNotEmpty) await _fillHanViet(src, hits.values);
      for (final h in hits.entries) {
        final e = h.value;
        final meaning = [
          if (e.hanViet.isNotEmpty) e.hanViet,
          if (e.vi.isNotEmpty) e.vi.first,
          if (e.en.isNotEmpty) e.en.first,
        ].join(' / ');
        latin.add(
          '- #${i + 1} "${h.key}" may be Japanese ${e.headword} (${e.reading}): $meaning',
        );
      }
    }
    if (sound.isEmpty && unknown.isEmpty && latin.isEmpty) return '';
    final b = StringBuffer(
      '\nAUTOMATIC DICTIONARY CHECKS. These come from a dictionary, not from '
      'understanding the meeting, and may be wrong. Use one only when the '
      'context of that line confirms it:\n',
    );
    if (sound.isNotEmpty) {
      b.writeln(
        'Same reading as a known term but written differently (a likely '
        'recognition error when the known term fits the context):',
      );
      sound.take(max).forEach(b.writeln);
    }
    if (latin.isNotEmpty) {
      b.writeln('Japanese words that may be written in Latin letters:');
      latin.take(max).forEach(b.writeln);
    }
    if (unknown.isNotEmpty) {
      b.writeln(
        'Kanji words not in the dictionary (usually names or specialist '
        'terms, sometimes misheard words):',
      );
      unknown.take(max).forEach(b.writeln);
    }
    return b.toString();
  }

  Future<List<(String, String)>> examples(String word) async {
    final src = await source();
    return src == null ? [] : src.examples(word);
  }

  Future<Map<String, String>> meta() async {
    final src = await source();
    return src == null ? {} : src.meta();
  }

  /// Notes on the meeting's terms for the analysis prompt: reading, Han-Viet
  /// and meanings of Japanese terms, Japanese for Vietnamese terms.
  Future<String> promptNotes(
    Iterable<String> terms, {
    String transcript = '',
    int max = 40,
  }) async {
    final src = await source();
    if (src == null) return '';
    final list = [
      for (final t in terms.map((x) => x.trim()).toSet())
        if (t.isNotEmpty) t,
    ];
    final jaTerms = list.where(hasJapanese).toSet();
    final viTerms = {
      for (final t in list)
        if (!hasJapanese(t)) t.toLowerCase(),
    };
    final ja = await src.jaByKeys(jaTerms);
    final vi = await src.viByKeys(viTerms);
    final picked = <String, DictEntry>{};
    for (final t in jaTerms) {
      final e = bestEntry(ja[t]);
      if (e != null) picked[t] = e;
    }
    // Japanese words written in Latin letters ("kaizen") in the meeting.
    for (final h in (await _romajiHits(src, transcript)).entries) {
      picked.putIfAbsent(h.key, () => h.value);
    }
    await _fillHanViet(src, picked.values);
    final lines = [
      for (final e in picked.entries) dictNoteLine(e.key, e.value),
      for (final t in viTerms)
        if (vi[t]?.ja.isNotEmpty ?? false)
          '- ${vi[t]!.word} — ja: ${vi[t]!.ja.join('、')}',
    ];
    return dictNotesBlock(lines.take(max).toList());
  }
}

// ------------------------------------------------------------------ SQLite

const _asset = 'assets/dict/dict.db';
const _versionAsset = 'assets/dict/dict_version.txt';

Future<DictSource?> _openAsset() async {
  final String version;
  try {
    version = (await rootBundle.loadString(_versionAsset)).trim();
  } catch (_) {
    return null; // This build has no dictionary.
  }
  final dir = await getApplicationSupportDirectory();
  final file = File('${dir.path}/dict.db');
  final stamp = File('${dir.path}/dict_version.txt');
  final current = await stamp.exists()
      ? (await stamp.readAsString()).trim()
      : '';
  if (current != version || !await file.exists()) {
    final data = await rootBundle.load(_asset);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    await tmp.rename(file.path);
    await stamp.writeAsString(version);
  }
  final db = await openDatabase(
    file.path,
    readOnly: true,
    singleInstance: true,
  );
  return SqliteDictSource(db);
}

class SqliteDictSource implements DictSource {
  SqliteDictSource(this.db);
  final Database db;

  static List<String> _split(Object? v, String sep) =>
      '${v ?? ''}'.split(sep).where((x) => x.trim().isNotEmpty).toList();

  static DictEntry _ja(Map<String, Object?> r) => DictEntry(
    id: r['id'] as int,
    kanji: _split(r['kanji'], '、'),
    kana: _split(r['kana'], '、'),
    common: r['common'] == 1,
    pos: '${r['pos'] ?? ''}',
    en: _split(r['en'], '\n'),
    vi: _split(r['vi'], '\n'),
  );

  static ViEntry _vi(Map<String, Object?> r) => ViEntry(
    word: '${r['word']}',
    pos: '${r['pos'] ?? ''}',
    gloss: _split(r['gloss'], '\n'),
    ja: _split(r['ja'], '、'),
  );

  /// Runs [query] with an IN (...) list in chunks below SQLite's limit.
  Future<List<Map<String, Object?>>> _inQuery(
    String Function(String marks) query,
    List<String> values,
  ) async {
    final out = <Map<String, Object?>>[];
    for (var i = 0; i < values.length; i += 500) {
      final chunk = values.sublist(
        i,
        i + 500 > values.length ? values.length : i + 500,
      );
      out.addAll(
        await db.rawQuery(
          query(List.filled(chunk.length, '?').join(',')),
          chunk,
        ),
      );
    }
    return out;
  }

  @override
  Future<Map<String, List<DictEntry>>> jaByKeys(Set<String> keys) async {
    if (keys.isEmpty) return {};
    final rows = await _inQuery(
      (m) =>
          'SELECT ja_key.k AS k, ja.* FROM ja_key JOIN ja ON ja.id = ja_key.id '
          'WHERE ja_key.k IN ($m) ORDER BY ja.common DESC, ja.id',
      keys.toList(),
    );
    final out = <String, List<DictEntry>>{};
    for (final r in rows) {
      out.putIfAbsent('${r['k']}', () => []).add(_ja(r));
    }
    return out;
  }

  @override
  Future<Map<String, ViEntry>> viByKeys(Set<String> lowerKeys) async {
    if (lowerKeys.isEmpty) return {};
    final rows = await _inQuery(
      (m) => 'SELECT * FROM vi WHERE k IN ($m) ORDER BY id',
      lowerKeys.toList(),
    );
    final out = <String, ViEntry>{};
    for (final r in rows) {
      out.putIfAbsent('${r['k']}', () => _vi(r));
    }
    return out;
  }

  @override
  Future<Map<String, List<DictEntry>>> jaByRomaji(Set<String> romaji) async {
    if (romaji.isEmpty) return {};
    final rows = await _inQuery(
      (m) =>
          'SELECT romaji.k AS k, ja.* FROM romaji JOIN ja ON ja.id = romaji.id '
          'WHERE romaji.k IN ($m) ORDER BY ja.common DESC, ja.id',
      romaji.toList(),
    );
    final out = <String, List<DictEntry>>{};
    for (final r in rows) {
      out.putIfAbsent('${r['k']}', () => []).add(_ja(r));
    }
    return out;
  }

  @override
  Future<Map<String, String>> hanReadings(Set<String> chars) async {
    final rows = await _inQuery(
      (m) => 'SELECT ch, hv FROM han WHERE ch IN ($m)',
      chars.toList(),
    );
    return {for (final r in rows) '${r['ch']}': '${r['hv']}'};
  }

  static String _like(String q) =>
      q.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  @override
  Future<List<DictEntry>> searchJa(String query, {int limit = 30}) async {
    final q = query.trim();
    final List<Map<String, Object?>> rows;
    if (hasJapanese(q)) {
      // Exact match first, then words starting with the query.
      rows = await db.rawQuery(
        'SELECT ja.* FROM ja WHERE ja.id IN ('
        'SELECT id FROM ja_key WHERE k >= ? AND k < ? LIMIT 200) '
        'ORDER BY (SELECT count(*) FROM ja_key x WHERE x.id = ja.id AND x.k = ?) DESC, '
        'ja.common DESC, length(ja.kanji) + length(ja.kana) LIMIT ?',
        [q, '$q￿', q, limit],
      );
    } else {
      // A Vietnamese or English meaning.
      final like = '%${_like(q)}%';
      rows = await db.rawQuery(
        "SELECT * FROM ja WHERE (vi != '' AND vi LIKE ? ESCAPE '\\') "
        "OR en LIKE ? ESCAPE '\\' "
        "ORDER BY vi != '' DESC, common DESC, length(en) LIMIT ?",
        [like, like, limit],
      );
    }
    return rows.map(_ja).toList();
  }

  @override
  Future<List<ViEntry>> searchVi(String query, {int limit = 20}) async {
    final q = query.trim().toLowerCase();
    final rows = await db.rawQuery(
      'SELECT * FROM vi WHERE k >= ? AND k < ? ORDER BY k = ? DESC, length(k), id LIMIT ?',
      [q, '$q￿', q, limit],
    );
    return rows.map(_vi).toList();
  }

  @override
  Future<List<(String, String)>> examples(String word, {int limit = 3}) async {
    final like = '%${_like(word)}%';
    final col = hasJapanese(word) ? 'ja' : 'vi';
    final rows = await db.rawQuery(
      "SELECT ja, vi FROM ex WHERE $col LIKE ? ESCAPE '\\' ORDER BY length($col) LIMIT ?",
      [like, limit],
    );
    return [for (final r in rows) ('${r['ja']}', '${r['vi']}')];
  }

  @override
  Future<Map<String, String>> meta() async {
    final rows = await db.rawQuery('SELECT k, v FROM meta');
    return {for (final r in rows) '${r['k']}': '${r['v']}'};
  }
}
