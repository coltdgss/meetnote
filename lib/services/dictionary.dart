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

import '../edition.dart';
import '../models.dart';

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

  /// Japanese names (JMnedict) written exactly like each key.
  Future<Map<String, List<NameEntry>>> namesByKeys(Set<String> keys);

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
  r'(?<![\p{L}\p{N}])[a-zA-Z]+(?![\p{L}\p{N}])',
  unicode: true,
);

/// Words in plain Latin letters (no Vietnamese marks), lowercased, that
/// could be romanized Japanese.
Set<String> latinWords(String text, {int minLength = 5}) => {
  for (final m in _latinWord.allMatches(text))
    if (m[0]!.length >= minLength) m[0]!.toLowerCase(),
};

/// [lower] as it is written in [text] ("Tanaka" for "tanaka").
String _original(String text, String lower) {
  final i = text.toLowerCase().indexOf(lower);
  return i < 0 ? lower : text.substring(i, i + lower.length);
}

/// A Japanese name from JMnedict.
class NameEntry {
  NameEntry({
    required this.text,
    required this.kana,
    this.type = '',
    this.en = '',
  });
  final String text;
  final String kana;

  /// surname, given, person, company, organization, product, place...
  final String type;

  /// Romanized form, e.g. Tanaka.
  final String en;
}

/// What the dictionary noticed in one transcript line.
class LineCheck {
  LineCheck(this.line);

  /// Index of the line (0 is the first).
  final int line;
  final sound = <({String wrong, String right, String reading})>[];
  final latin = <({String word, DictEntry entry})>[];
  final unknown = <String>[];
  final names = <NameEntry>[];

  bool get isEmpty =>
      sound.isEmpty && latin.isEmpty && unknown.isEmpty && names.isEmpty;
}

String _meaning(DictEntry e) => [
  if (e.hanViet.isNotEmpty) e.hanViet,
  if (e.vi.isNotEmpty) e.vi.first,
  if (e.en.isNotEmpty) e.en.first,
].join(' / ');

/// The dictionary checks as a block for the term pass prompt.
String formatHints(
  List<LineCheck> checks, {
  Map<int, List<String>> unsure = const {},
  int max = 40,
}) {
  final sound = <String>[], latin = <String>[], unknown = <String>[];
  final names = <String>[], low = <String>[];
  for (final c in checks) {
    final n = c.line + 1;
    for (final h in c.sound) {
      final r = h.reading.isEmpty ? '' : ' (${h.reading})';
      sound.add('- #$n "${h.wrong}" sounds like known term ${h.right}$r');
    }
    for (final h in c.latin) {
      latin.add(
        '- #$n "${h.word}" may be Japanese ${h.entry.headword} '
        '(${h.entry.reading}): ${_meaning(h.entry)}',
      );
    }
    if (c.unknown.isNotEmpty) unknown.add('- #$n ${c.unknown.join(', ')}');
    for (final x in c.names) {
      names.add(
        '- #$n ${x.text} (${x.kana}, ${x.type}${x.en.isEmpty ? '' : ', ${x.en}'})',
      );
    }
  }
  for (final e in unsure.entries) {
    if (e.value.isNotEmpty) low.add('- #${e.key + 1} ${e.value.join(', ')}');
  }
  if ([sound, latin, unknown, names, low].every((l) => l.isEmpty)) return '';
  final b = StringBuffer(
    '\nAUTOMATIC CHECKS. These come from a dictionary and from speech '
    'recognition scores, not from understanding the meeting, and may be '
    'wrong. Use one only when the context of that line confirms it:\n',
  );
  void section(String title, List<String> items) {
    if (items.isEmpty) return;
    b.writeln(title);
    items.take(max).forEach(b.writeln);
  }

  section(
    'Same sound as a known term or participant but written differently '
    '(a likely recognition error when the known one fits the context):',
    sound,
  );
  section('Japanese words that may be written in Latin letters:', latin);
  section('Words speech recognition was unsure of:', low);
  section('Japanese names found in the name dictionary (JMnedict):', names);
  section(
    'Kanji words in no dictionary (names, specialist terms, or misheard '
    'words):',
    unknown,
  );
  return b.toString();
}

/// Lines to show as "check this" in the transcript.
List<Doubt> doubtsFor(
  List<Segment> segments,
  List<LineCheck> checks, {
  double minConfidence = 0.75,
}) {
  final out = <Doubt>[];
  for (final c in checks) {
    if (c.line >= segments.length) continue;
    for (final h in c.sound) {
      out.add(Doubt(line: c.line, kind: 'sound', text: h.wrong, hint: h.right));
    }
    for (final h in c.latin) {
      out.add(
        Doubt(
          line: c.line,
          kind: 'latin',
          text: h.word,
          hint: '${h.entry.headword} ${h.entry.reading}'.trim(),
        ),
      );
    }
    for (final u in c.unknown) {
      out.add(Doubt(line: c.line, kind: 'unknown', text: u));
    }
  }
  for (var i = 0; i < segments.length; i++) {
    final s = segments[i];
    final conf = s.confidence;
    if (s.unsure.isNotEmpty || (conf != null && conf < minConfidence)) {
      out.add(
        Doubt(
          line: i,
          kind: 'unsure',
          text: s.unsure.join(', '),
          hint: conf == null ? '' : '${(conf * 100).round()}%',
        ),
      );
    }
  }
  out.sort((a, b) => a.line.compareTo(b.line));
  return out;
}

/// One line per term for the analysis prompt.
String dictNoteLine(String term, DictEntry e, {String? aiMeaning}) {
  final b = StringBuffer('- $term');
  if (e.headword != term) b.write(' (${e.headword})');
  if (e.reading.isNotEmpty && e.reading != term) b.write(' 【${e.reading}】');
  if (e.hanViet.isNotEmpty) b.write(' Hán Việt: ${e.hanViet}');
  final parts = <String>[
    if (e.vi.isNotEmpty) 'vi: ${e.vi.take(2).join(' / ')}',
    if (e.vi.isEmpty && aiMeaning != null) 'vi (AI): $aiMeaning',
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
  Future<({List<DictEntry> ja, List<ViEntry> vi, List<NameEntry> names})>
  search(String query) async {
    final q = query.trim();
    final src = await source();
    if (src == null || q.isEmpty) {
      return (ja: <DictEntry>[], vi: <ViEntry>[], names: <NameEntry>[]);
    }
    final ja = await src.searchJa(q);
    final vi = hasJapanese(q) ? <ViEntry>[] : await src.searchVi(q);
    final names = hasJapanese(q)
        ? (await _names(src, {q}))[q] ?? <NameEntry>[]
        : <NameEntry>[];
    await _fillHanViet(src, ja);
    return (ja: ja, vi: vi, names: names.take(5).toList());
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

  /// Checks every transcript line against the dictionary: spans read like
  /// a known term but written differently, Japanese written in Latin
  /// letters, kanji words the dictionary does not know, and Japanese names.
  Future<List<LineCheck>> checkLines(
    List<String> lines,
    Iterable<String> knownTerms,
  ) async {
    final src = await source();
    if (src == null) return [];
    final terms = {
      for (final t in knownTerms)
        if (hasJapanese(t.trim())) t.trim(),
    };
    final termEntries = await src.jaByKeys(terms);
    final termNames = await _names(
      src,
      terms.where((t) => !termEntries.containsKey(t)).toSet(),
    );
    final byReading = <String, String>{};
    final byLatin = <String, String>{};
    for (final t in terms) {
      final readings = _kanaOnly.hasMatch(t)
          ? {toHiragana(t)}
          : {
              for (final e in termEntries[t] ?? const <DictEntry>[])
                ...e.kana.map(toHiragana),
              for (final n in termNames[t] ?? const <NameEntry>[])
                toHiragana(n.kana),
            };
      for (final r in readings) {
        if (r.runes.length >= 3) byReading.putIfAbsent(r, () => t);
      }
      for (final n in termNames[t] ?? const <NameEntry>[]) {
        final latin = n.en.toLowerCase();
        if (RegExp(r'^[a-z]{3,}$').hasMatch(latin)) {
          byLatin.putIfAbsent(latin, () => t);
        }
      }
    }
    final readingOf = {for (final e in byReading.entries) e.value: e.key};
    final known = await src.jaByKeys(
      japaneseCandidates(lines.join('\n'), maxLen: 8),
    );
    final out = <LineCheck>[];
    for (var i = 0; i < lines.length; i++) {
      final c = LineCheck(i);
      final unknown = <String>[];
      for (final (_, run) in japaneseRuns(lines[i])) {
        final tokens = readingTokens(run, known);
        for (final h in soundAlikes(tokens, byReading)) {
          c.sound.add((
            wrong: h.wrong,
            right: h.right,
            reading: readingOf[h.right] ?? '',
          ));
        }
        unknown.addAll(unknownKanji(tokens));
      }
      if (unknown.isNotEmpty) {
        final names = await _names(src, unknown.toSet());
        for (final u in unknown) {
          final n = names[u];
          if (n != null && n.isNotEmpty) {
            c.names.add(n.first);
          } else if (!c.unknown.contains(u)) {
            c.unknown.add(u);
          }
        }
      }
      // Known names said in Latin letters ("Tanaka" for 田中).
      for (final w in latinWords(lines[i], minLength: 3)) {
        final t = byLatin[w];
        if (t != null) {
          c.sound.add((wrong: _original(lines[i], w), right: t, reading: ''));
        }
      }
      final hits = await _romajiHits(src, lines[i]);
      if (hits.isNotEmpty) await _fillHanViet(src, hits.values);
      for (final h in hits.entries) {
        if (byLatin.containsKey(h.key)) continue;
        c.latin.add((word: _original(lines[i], h.key), entry: h.value));
      }
      if (!c.isEmpty) out.add(c);
    }
    return out;
  }

  Future<Map<String, List<NameEntry>>> _names(
    DictSource src,
    Set<String> keys,
  ) async {
    if (keys.isEmpty) return {};
    try {
      return await src.namesByKeys(keys);
    } catch (e) {
      return {}; // Older dictionary file without names.
    }
  }

  /// Hints for the term pass. Lines are numbered like the transcript (#1 is
  /// the first line). [unsure] maps a line index to words speech
  /// recognition was unsure of.
  Future<String> transcriptHints(
    List<String> lines,
    Iterable<String> knownTerms, {
    Map<int, List<String>> unsure = const {},
    int max = 40,
  }) async {
    final checks = await checkLines(lines, knownTerms);
    return formatHints(checks, unsure: unsure, max: max);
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
    Map<String, String> meanings = const {},
    int max = 40,
  }) async {
    final list = [
      for (final t in terms.map((x) => x.trim()).toSet())
        if (t.isNotEmpty) t,
    ];
    final jaTerms = list.where(hasJapanese).toSet();
    final src = await source();
    if (src == null) {
      return dictNotesBlock(
        [
          for (final t in jaTerms)
            if (meanings[t] != null) '- $t — vi (AI): ${meanings[t]}',
        ].take(max).toList(),
      );
    }
    final viTerms = {
      for (final t in list)
        if (!hasJapanese(t)) t.toLowerCase(),
    };
    final ja = await src.jaByKeys(jaTerms);
    final vi = await src.viByKeys(viTerms);
    final names = await _names(
      src,
      jaTerms.where((t) => !ja.containsKey(t)).toSet(),
    );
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
      for (final e in picked.entries)
        dictNoteLine(e.key, e.value, aiMeaning: meanings[e.key]),
      for (final t in jaTerms)
        if (!picked.containsKey(t))
          if (names[t]?.first case final n?)
            '- $t 【${n.kana}】 name (${n.type}${n.en.isEmpty ? '' : ', ${n.en}'})'
          else if (meanings[t] != null)
            '- $t — vi (AI): ${meanings[t]}',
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
  if (isPlayEdition) return null; // The Play build ships no dictionary.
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
  Future<Map<String, List<NameEntry>>> namesByKeys(Set<String> keys) async {
    if (keys.isEmpty) return {};
    final rows = await _inQuery(
      (m) => 'SELECT * FROM name WHERE k IN ($m) LIMIT 2000',
      keys.toList(),
    );
    final out = <String, List<NameEntry>>{};
    for (final r in rows) {
      out
          .putIfAbsent('${r['k']}', () => [])
          .add(
            NameEntry(
              text: '${r['k']}',
              kana: '${r['kana']}',
              type: '${r['type'] ?? ''}',
              en: '${r['en'] ?? ''}',
            ),
          );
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
