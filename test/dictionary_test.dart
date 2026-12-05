import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/dictionary.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/stt.dart';

DictEntry _e(
  int id,
  List<String> kanji,
  List<String> kana, {
  List<String> en = const [],
  List<String> vi = const [],
  bool common = false,
}) =>
    DictEntry(id: id, kanji: kanji, kana: kana, en: en, vi: vi, common: common);

/// In-memory stand-in for the SQLite dictionary.
class FakeSource implements DictSource {
  final ja = <DictEntry>[
    _e(
      1,
      ['会議'],
      ['かいぎ'],
      en: ['meeting, conference'],
      vi: ['cuộc họp'],
      common: true,
    ),
    _e(2, ['予算'], ['よさん'], en: ['budget'], common: true),
    _e(3, ['会'], ['かい'], en: ['society']),
    _e(4, [], ['です'], en: ['be']),
    _e(5, ['東京'], ['とうきょう'], vi: ['Tokyo']),
    _e(6, ['会議室'], ['かいぎしつ'], en: ['meeting room']),
    _e(7, ['機関'], ['きかん'], en: ['organ, agency']),
    _e(8, ['期間'], ['きかん'], en: ['period'], common: true),
    _e(9, ['改善'], ['かいぜん'], en: ['improvement'], common: true),
    _e(10, [], ['は'], en: ['topic marker']),
    _e(11, [], ['の'], en: ['possessive']),
  ];
  final romaji = {'kaizen': 9, 'kaigi': 1};
  final names = {
    '田中': [NameEntry(text: '田中', kana: 'たなか', type: 'surname', en: 'Tanaka')],
    '鈴森': [
      NameEntry(text: '鈴森', kana: 'すずもり', type: 'surname', en: 'Suzumori'),
    ],
  };

  @override
  Future<Map<String, List<NameEntry>>> namesByKeys(Set<String> keys) async => {
    for (final k in keys) k: ?names[k],
  };
  final vi = <String, ViEntry>{
    'cuộc họp': ViEntry(word: 'cuộc họp', gloss: ['buổi họp'], ja: ['会議']),
    'họp': ViEntry(word: 'họp', gloss: ['tụ tập bàn bạc']),
    'ngân sách': ViEntry(word: 'ngân sách', gloss: ['quỹ tiền'], ja: ['予算']),
  };
  final han = {
    '会': 'hội',
    '議': 'nghị',
    '予': 'dự',
    '算': 'toán',
    '東': 'đông',
    '改': 'cải',
    '善': 'thiện',
  };

  @override
  Future<Map<String, List<DictEntry>>> jaByRomaji(Set<String> keys) async => {
    for (final k in keys)
      if (romaji[k] case final id?) k: ja.where((e) => e.id == id).toList(),
  };

  @override
  Future<Map<String, List<DictEntry>>> jaByKeys(Set<String> keys) async => {
    for (final k in keys)
      if (ja.where((e) => e.kanji.contains(k) || e.kana.contains(k)).toList()
          case final l when l.isNotEmpty)
        k: l,
  };

  @override
  Future<Map<String, ViEntry>> viByKeys(Set<String> lowerKeys) async => {
    for (final k in lowerKeys)
      if (vi[k] != null) k: vi[k]!,
  };

  @override
  Future<Map<String, String>> hanReadings(Set<String> chars) async => {
    for (final c in chars)
      if (han[c] != null) c: han[c]!,
  };

  @override
  Future<List<DictEntry>> searchJa(String query, {int limit = 30}) async =>
      ja.where((e) => e.headword.startsWith(query)).toList();

  @override
  Future<List<ViEntry>> searchVi(String query, {int limit = 20}) async =>
      vi.values.where((e) => e.word.startsWith(query)).toList();

  @override
  Future<List<(String, String)>> examples(String word, {int limit = 3}) async =>
      [];

  @override
  Future<Map<String, String>> meta() async => {'version': 'test'};
}

void main() {
  test('Han-Viet reading only for words written fully in kanji', () {
    final r = {'会': 'hội', '議': 'nghị', '人': 'nhân'};
    expect(hanVietOf('会議', r), 'hội nghị');
    expect(hanVietOf('人々', r), 'nhân nhân');
    expect(hanVietOf('会う', r), '');
    expect(hanVietOf('会社', r), '');
  });

  test('Japanese candidates cover every substring of each run', () {
    final c = japaneseCandidates('A: 会議です。OK', maxLen: 4);
    expect(c, containsAll(['会', '会議', '会議で', '会議です', 'です', 'す']));
    expect(c.any((x) => x.contains('A') || x.contains('。')), isFalse);
  });

  test('longest match prefers longer words and skips particles', () {
    final known = {'会', '会議', '会議室', 'です', 'は', '予算'};
    expect(longestMatches('会議室は予算です', known), ['会議室', '予算']);
    expect(longestMatches('会議は', known), ['会議']);
  });

  test('Vietnamese matches use the longest phrase', () {
    final known = {'cuộc họp', 'họp', 'ngân sách'};
    expect(vietnameseMatches('Cuộc họp bàn về ngân sách. Họp lại', known), [
      'cuộc họp',
      'ngân sách',
      'họp',
    ]);
    expect(vietnameseCandidates('Cuộc họp 会議'), contains('cuộc họp'));
  });

  test('words in a mixed transcript line', () async {
    final d = Dictionary(() async => FakeSource());
    final words = await d.wordsIn('会議室で予算について。Cuộc họp về ngân sách, họp');
    expect(words.map((w) => w.text), ['会議室', '予算', 'cuộc họp', 'ngân sách']);
    expect(bestEntry(words[1].ja)!.hanViet, 'dự toán');
  });

  test('no dictionary means empty answers, never an error', () async {
    final d = Dictionary(() async => null);
    expect(await d.available, isFalse);
    expect(await d.wordsIn('会議'), isEmpty);
    expect(await d.promptNotes(['会議']), '');
    final failing = Dictionary(() => Future.error('broken'));
    expect(await failing.available, isFalse);
  });

  test('prompt notes give reading, Han-Viet and meanings', () async {
    final d = Dictionary(() async => FakeSource());
    final notes = await d.promptNotes(['会議', 'ngân sách', 'Lan', '会議']);
    expect(
      notes,
      contains(
        '- 会議 【かいぎ】 Hán Việt: hội nghị — vi: cuộc họp; en: meeting, conference',
      ),
    );
    expect(notes, contains('- ngân sách — ja: 予算'));
    expect(notes, isNot(contains('Lan')));
    expect('\n'.allMatches(notes).length, 3);

    final m = Meeting(
      id: '1',
      title: '#',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
      segments: [Segment(speaker: 'A', text: '会議', start: 0, end: 1)],
    );
    final prompt = transcriptForPrompt(m, dictNotes: notes);
    expect(prompt, contains('Dictionary notes'));
    expect(
      prompt.indexOf('Dictionary notes'),
      lessThan(prompt.indexOf('Transcript:')),
    );
  });

  test('reading tokens and sound-alike spans', () async {
    final src = FakeSource();
    final known = await src.jaByKeys(
      japaneseCandidates('期間のきかんは鈴森', maxLen: 8),
    );
    final tokens = readingTokens('期間のきかんは鈴森', known);
    expect(tokens.map((t) => t.text), ['期間', 'の', 'きかん', 'は', '鈴', '森']);
    expect(tokens.first.readings, {'きかん'});
    expect(toHiragana('キカン'), 'きかん');
    final hits = soundAlikes(tokens, {'きかん': '機関'});
    expect(hits.map((h) => (h.wrong, h.right)), [('期間', '機関'), ('きかん', '機関')]);
    // The known term written correctly is not a hit.
    expect(soundAlikes(readingTokens('機関', known), {'きかん': '機関'}), isEmpty);
    expect(unknownKanji(tokens), ['鈴森']);
    expect(latinWords('Hôm nay kaizen quy trình, KAIGI lúc 3h, abc'), {
      'kaizen',
      'kaigi',
    });
  });

  test('transcript hints for the term pass', () async {
    final d = Dictionary(() async => FakeSource());
    final hints = await d.transcriptHints(
      ['今月のキカンは長い', 'Chúng ta cần kaizen quy trình', '鈴森さんの会議'],
      ['機関', 'Lan'],
    );
    expect(hints, contains('- #1 "キカン" sounds like known term 機関 (きかん)'));
    expect(
      hints,
      contains(
        '- #2 "kaizen" may be Japanese 改善 (かいぜん): cải thiện / improvement',
      ),
    );
    expect(hints, contains('- #3 鈴森'));
    expect(hints, isNot(contains('会議')));
    expect(await d.transcriptHints(['会議'], const []), '');
    final words = await d.wordsIn('Làm kaizen đi');
    expect(words.single.text, 'kaizen');
    expect(bestEntry(words.single.ja)!.hanViet, 'cải thiện');
    final notes = await d.promptNotes(const [], transcript: 'cần kaizen');
    expect(notes, contains('- kaizen (改善) 【かいぜん】 Hán Việt: cải thiện'));
  });

  test('names, Latin names, unknown kanji and doubts', () async {
    final d = Dictionary(() async => FakeSource());
    final lines = ['鈴森さんの予算', 'Anh Tanaka nói về kaizen', 'たなかさんの会議', '謎謎の件'];
    final checks = await d.checkLines(lines, ['田中']);
    expect(checks.map((c) => c.line), [0, 1, 2, 3]);
    expect(checks[0].names.single.kana, 'すずもり');
    expect(checks[0].unknown, isEmpty);
    expect(checks[1].sound.single, (wrong: 'Tanaka', right: '田中', reading: ''));
    expect(checks[1].latin.single.entry.headword, '改善');
    expect(checks[2].sound.single.wrong, 'たなか');
    expect(checks[3].unknown, ['謎謎', '件']);

    final segs = [
      for (final (i, l) in lines.indexed)
        Segment(
          speaker: 'A',
          text: l,
          start: i.toDouble(),
          end: i + 1.0,
          confidence: i == 0 ? 0.6 : 0.95,
          unsure: i == 0 ? ['予算'] : const [],
        ),
    ];
    final doubts = doubtsFor(segs, checks);
    expect(doubts.map((x) => (x.line, x.kind)), [
      (0, 'unsure'),
      (1, 'sound'),
      (1, 'latin'),
      (2, 'sound'),
      (3, 'unknown'),
      (3, 'unknown'),
    ]);
    expect(doubts[0].hint, '60%');
    expect(doubts[2].hint, '改善 かいぜん');

    final hints = formatHints(
      checks,
      unsure: {
        0: ['予算'],
      },
    );
    expect(hints, contains('- #1 鈴森 (すずもり, surname, Suzumori)'));
    expect(hints, contains('Words speech recognition was unsure of:\n- #1 予算'));
    expect(hints, contains('- #2 "Tanaka" sounds like known term 田中'));

    final m = Meeting(
      id: '1',
      title: '#',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
      segments: segs,
      doubts: doubts,
    );
    final back = Meeting.fromJson(m.toJson());
    expect(back.doubts.length, 6);
    expect(back.doubts[1].hint, '田中');
    expect(back.segments[0].unsure, ['予算']);
    expect(back.segments[0].confidence, 0.6);
    // A fix keeps the unsure words that are still in the line.
    expect(back.segments[0].withText('鈴森さんの予算。').unsure, ['予算']);
    expect(back.segments[0].withText('鈴森さんの話').unsure, isEmpty);
  });

  test('unsure words from AssemblyAI word scores', () {
    expect(
      unsureWords([
        {'text': 'xin', 'confidence': 0.9},
        {'text': 'PLX', 'confidence': 0.3},
        {'text': 'PLX', 'confidence': 0.2},
        {'text': 'chào', 'confidence': 0.45},
      ]),
      ['PLX', 'chào'],
    );
    expect(unsureWords(null), isEmpty);
  });

  test('AI meanings are parsed and used in notes', () async {
    final meanings = parseMeanings([
      {'term': '稟議', 'reading': 'りんぎ', 'vi': 'xin phê duyệt nội bộ'},
      {'term': 'x', 'reading': '', 'vi': ''},
      'bad',
    ]);
    expect(meanings, {'稟議': '【りんぎ】 xin phê duyệt nội bộ'});
    final d = Dictionary(() async => FakeSource());
    final notes = await d.promptNotes(
      ['稟議', '予算', '田中'],
      meanings: {...meanings, '予算': 'ngân sách'},
    );
    expect(notes, contains('- 稟議 — vi (AI): 【りんぎ】 xin phê duyệt nội bộ'));
    expect(
      notes,
      contains('予算 【よさん】 Hán Việt: dự toán — vi (AI): ngân sách; en: budget'),
    );
    expect(notes, contains('- 田中 【たなか】 name (surname, Tanaka)'));
    // Without a dictionary the AI meanings still reach the analysis.
    final none = Dictionary(() async => null);
    expect(
      await none.promptNotes(['稟議'], meanings: meanings),
      contains('稟議 — vi (AI)'),
    );
  });

  test('search fills Han-Viet', () async {
    final d = Dictionary(() async => FakeSource());
    final r = await d.search('会議');
    expect(r.ja.first.hanViet, 'hội nghị');
    expect(r.vi, isEmpty);
    final v = await d.search('ngân');
    expect(v.vi.single.ja, ['予算']);
  });
}
