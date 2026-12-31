import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:meetnote/legal.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/home_screen.dart';
import 'package:meetnote/screens/language_packs_screen.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/screens/term_pairs_screen.dart';
import 'package:meetnote/screens/translate_ui.dart';
import 'package:meetnote/services/ai_translator.dart';
import 'package:meetnote/services/keep_alive.dart';
import 'package:meetnote/services/keep_meaning.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/live_translate.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/sync.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/services/term_pairs.dart';
import 'package:meetnote/services/translate_packs.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Writes the language in front: "ja:text". Going back takes it off, so
/// nothing seems to drift unless [answer] says otherwise.
class _Engine extends TranslateEngine {
  final asked = <String>[];
  final have = <String>{'en'};
  bool broken = false;
  bool hang = false;
  Completer<void>? slow;
  final got = <String>[];
  bool online = true;
  int closed = 0;
  int looked = 0;
  String? Function(String text, String from, String to)? answer;
  Map<String, double> sure = {};

  @override
  bool get available => true;
  @override
  Future<Set<String>> models() async {
    looked++;
    if (broken) throw Exception('no answer');
    return {...have};
  }

  @override
  Future<void> download(String lang) async {
    await slow?.future;
    if (!online) throw Exception('offline');
    got.add(lang);
    have.add(lang);
  }

  @override
  Future<void> delete(String lang) async => have.remove(lang);
  @override
  Future<Map<String, double>> identify(String text) async => sure;
  @override
  Future<String> translate(String text, String from, String to) async {
    asked.add('$from>$to $text');
    if (hang) await Completer<void>().future;
    return answer?.call(text, from, to) ??
        (text.startsWith('$from:') ? text.substring(3) : '$to:$text');
  }

  @override
  Future<void> close() async => closed++;
}

class _FakeMic extends RecordPlatform {
  final sound = StreamController<Uint8List>.broadcast();

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;
  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async => sound.stream;
  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  Future<bool> isRecording(String recorderId) async => false;
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  Future<void> cancel(String recorderId) async {}
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLive extends LiveConnection {
  final _done = Completer<void>();
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

/// Soniox, given its answers by the test.
class _FakeSoniox extends SonioxLive {
  _FakeSoniox() : super('k', language: 'vi+ja');
  final _over = Completer<void>();
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async => close();
  @override
  void close() {
    if (!_over.isCompleted) _over.complete();
  }

  @override
  Future<void> get done => _over.future;
}

Segment _seg(String text, [double at = 0]) =>
    Segment(speaker: 'A', text: text, start: at, end: at + 2);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Engine engine;

  /// As the app begins, before anything is loaded.
  final fromStart = Settings.instance.liveTranslate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'batteryGuideShown': true,
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    await Settings.instance.load();
    // Loading keeps what is not saved: the test before.
    Settings.instance
      ..legalAccepted = legalVersion
      ..liveTranslate = false
      ..translateNoticeSeen = true
      ..translateTo = ''
      ..translateNotice = true
      ..termPairs = [];
    TranslateEngine.instance = engine = _Engine();
  });
  tearDown(() => TranslateEngine.instance = MlKitEngine());

  const ses = TermPair(words: {'vi': 'kỹ sư cầu nối', 'ja': 'ブリッジSE'});

  group('glossary file', () {
    test('titles say what each column is', () {
      final r = readPairTable(
        '日本語,Tiếng Việt,備考\nブリッジSE,kỹ sư cầu nối,"SE, not PM"\n覚書,,\n',
        project: 'p',
      );
      expect(r.columns, ['ja', 'vi', 'note']);
      expect(r.pairs.single['vi'], 'kỹ sư cầu nối');
      expect(r.pairs.single.note, 'SE, not PM');
      expect(r.pairs.single.project, 'p');
    });

    test('without titles the writing tells the languages', () {
      final r = readPairTable('biên bản ghi nhớ\t覚え書き\tghi chú\n');
      expect(r.columns, ['vi', 'ja', 'note']);
      expect(r.pairs.single['ja'], '覚え書き');
    });

    test('a term given twice is taken once', () {
      final r = readPairTable('vi;en\nphái cử;dispatch\nPhái cử;send\n');
      expect(r.pairs, hasLength(1));
      expect(r.pairs.single['en'], 'dispatch');
    });

    test('anything else gives nothing', () {
      expect(readPairTable('').pairs, isEmpty);
      expect(readPairTable('just some text\nand more').pairs, isEmpty);
    });
  });

  group('sync', () {
    test('pairs added on two devices are both kept', () {
      final r = mergeLearned(
        {
          'termPairs': <String>['a', 'c'],
        },
        {
          'termPairs': <String>['a', 'b'],
        },
        base: {
          'termPairs': <String>['a'],
        },
      );
      expect(r['termPairs'], unorderedEquals(['a', 'b', 'c']));
    });

    test('an older app without pairs does not remove them', () {
      final r = mergeLearned(
        {
          'termPairs': <String>['a'],
        },
        {'glossary': ''},
        base: {
          'termPairs': <String>['a'],
        },
      );
      expect(r['termPairs'], ['a']);
    });
  });

  group('keeping the meaning', () {
    test('fillers and stutter go, words stay', () {
      expect(withoutFillers('あの、えっと、まあ、中身に関しては分からない。', 'ja'), '中身に関しては分からない。');
      expect(withoutFillers('あの人はまだです。', 'ja'), 'あの人はまだです。');
      expect(withoutFillers('Ờ, ừm em nghĩ là được', 'vi'), 'em nghĩ là được');
      expect(withoutFillers('Um, we we we agree', 'en'), 'we agree');
      expect(withoutFillers('xanh xanh', 'vi'), 'xanh xanh');
      // Nothing else was said.
      expect(withoutFillers('えっと', 'ja'), 'えっと');
    });

    test('numbers are compared by value', () {
      expect(lostNumbers('2,5 triệu yên', 'vi', '250万円です', 'ja'), isEmpty);
      expect(lostNumbers('1.500 người', 'vi', '1,500 people', 'en'), isEmpty);
      expect(lostNumbers('30 sinh viên', 'vi', '13人の学生', 'ja'), ['30']);
      // Often written as a word.
      expect(lostNumbers('3月まで', 'ja', 'by March', 'en'), isEmpty);
    });

    test('a term keeps the words of the glossary', () async {
      final r = await translateKeeping(
        engine,
        'Mười kỹ sư cầu nối',
        'vi',
        'ja',
        terms: [ses],
      );
      expect(engine.asked.first, 'vi>ja Mười X0Z');
      expect(r.text, 'ja:Mười ブリッジSE');
      expect(r.doubt, isFalse);
    });

    test('marks stand apart in Japanese, and leave no gap', () async {
      final r = await translateKeeping(
        engine,
        'ブリッジSEを派遣します',
        'ja',
        'zh',
        terms: [
          const TermPair(words: {'ja': 'ブリッジSE', 'zh': '橋接工程師'}),
        ],
      );
      expect(engine.asked.first, 'ja>zh X0Z を派遣します');
      expect(r.text, 'zh:橋接工程師を派遣します');
      // The term alone needs no translator.
      engine.asked.clear();
      final one = await translateKeeping(
        engine,
        'ブリッジSE。',
        'ja',
        'vi',
        terms: [ses],
      );
      expect(one.text, 'kỹ sư cầu nối 。');
      expect(engine.asked, isEmpty);
    });

    test('into English the term itself goes in', () async {
      final r = await translateKeeping(
        engine,
        'Mười kỹ sư cầu nối',
        'vi',
        'en',
        terms: [
          const TermPair(
            words: {'vi': 'kỹ sư cầu nối', 'en': 'bridge engineers'},
          ),
        ],
      );
      expect(engine.asked.first, 'vi>en Mười bridge engineers');
      expect(r.text, 'en:Mười bridge engineers');
    });

    test('a lost term is added behind the plain translation', () async {
      engine.answer = (text, from, to) =>
          to == 'vi' ? 'Mười kỹ sư cầu nối' : '10人';
      final r = await translateKeeping(
        engine,
        'Mười kỹ sư cầu nối',
        'vi',
        'ja',
        terms: [ses],
      );
      expect(r.text, '10人 [ブリッジSE]');
      expect(r.doubt, isTrue);
    });

    test('a line that comes back as something else is doubted', () async {
      engine.answer = (text, from, to) =>
          to == 'vi' ? 'Trời hôm nay đẹp quá' : '何か';
      final r = await translateKeeping(
        engine,
        'Chi phí do bên anh chịu',
        'vi',
        'ja',
      );
      expect(r.text, '何か');
      expect(r.doubt, isTrue);
    });

    test('names stay, but not words that look like one', () async {
      await translateKeeping(
        engine,
        'Anh Tiến gửi anh Kuno',
        'vi',
        'ja',
        names: ['Tiến', 'Kuno', 'Anh', '久野'],
      );
      expect(engine.asked.first, 'vi>ja Anh X0Z gửi anh X1Z');
    });

    test('key words are found once each', () {
      const text = 'Mười kỹ sư cầu nối, 30 người';
      expect(
        [
          for (final (a, b) in keyWords(text, 'vi', [ses], const []))
            text.substring(a, b),
        ],
        ['kỹ sư cầu nối', '30'],
      );
    });

    test('the language of a line', () async {
      Future<String?> of(String s, List<String> l) => lineLang(s, l, engine);
      expect(await of('はい', ['vi', 'ja']), 'ja');
      expect(await of('được rồi', ['en', 'vi']), 'vi');
      expect(await of('派遣', ['vi', 'ja']), 'ja');
      expect(await of('123', ['vi', 'ja']), isNull);
      expect(await of('네', ['vi', 'ja']), isNull);
      engine.sure = {'en': .9, 'de': .1};
      expect(await of('we agree', ['de', 'en']), 'en');
    });
  });

  test('both sides can follow', () {
    expect(targetLang('ja', ['vi', 'ja'], 'vi'), 'vi');
    expect(targetLang('vi', ['vi', 'ja'], 'vi'), 'ja');
    expect(targetLang('en', ['vi', 'ja', 'en'], 'vi'), 'vi');
    expect(targetLang('vi', ['vi'], 'vi', other: 'ja'), 'ja');
    expect(targetLang('vi', ['vi'], 'vi'), isNull);
    expect(neededPacks(['ja', 'en'], 'vi', null), ['vi', 'ja']);
  });

  group('live lines', () {
    late LiveTranscriber live;
    late LiveTranslator tr;
    var terms = <TermPair>[];

    LiveTranslator start() => LiveTranslator(
      live,
      spoken: () => ['vi', 'ja'],
      reader: () => 'vi',
      other: () => 'ja',
      terms: () => terms,
    );
    setUp(() {
      engine.have.addAll(['vi', 'ja']);
      terms = [];
      live = LiveTranscriber('local', _FakeLive.new);
    });

    void say(String text) {
      live.lines.add(_seg(text, live.lines.length * 3.0));
      tr.settle();
    }

    test('each line gets its translation and stays as it was', () async {
      tr = start();
      say('はい、分かりました');
      say('Dạ vâng ạ');
      await tr.settle();
      expect(live.lines.map((l) => l.text), ['はい、分かりました', 'Dạ vâng ạ']);
      expect(live.lines.map((l) => l.translation), [
        'vi:はい、分かりました',
        'ja:Dạ vâng ạ',
      ]);
      expect(live.lines.map((l) => l.lang), ['ja', 'vi']);
      expect(engine.got, isEmpty);
      tr.close();
      expect(engine.closed, 1);
    });

    test('packs are not fetched unasked; what was said waits', () async {
      engine.have.removeAll(['vi', 'ja']);
      final packs = TranslatePacks.instance;
      tr = start();
      say('はい、分かりました');
      await tr.settle();
      expect(live.lines.single.translation, isNull);
      expect(engine.got, isEmpty);
      expect(tr.missing, ['vi', 'ja']);
      engine.online = false;
      await packs.get(tr.missing);
      expect(packs.failed, {'vi', 'ja'});
      expect(packs.loading, isNull);
      engine.online = true;
      await packs.get(tr.missing);
      await tr.settle();
      expect(packs.failed, isEmpty);
      expect(tr.missing, isEmpty);
      expect(live.lines.single.translation, 'vi:はい、分かりました');
      tr.close();
    });

    test('packs that cannot be looked up are said, and tried again', () async {
      engine.broken = true;
      tr = start();
      say('はい、分かりました');
      await tr.settle();
      expect(TranslatePacks.instance.lookFailed, isTrue);
      expect(tr.waitOf(live.lines.single), LineWait.pack);
      engine.broken = false;
      await tr.retry();
      await tr.settle();
      expect(TranslatePacks.instance.lookFailed, isFalse);
      expect(live.lines.single.translation, 'vi:はい、分かりました');
      tr.close();
    });

    test('lines that fail are said, one alone is not', () async {
      await TranslatePacks.instance.refresh();
      engine.answer = (_, _, _) => throw Exception('no model');
      tr = start();
      say('Dạ vâng ạ');
      await tr.settle();
      expect(tr.failing, isFalse);
      expect(tr.waitOf(live.lines.first), LineWait.failed);
      say('Em hiểu rồi');
      await tr.settle();
      expect(tr.failing, isTrue);
      engine.answer = null;
      await tr.retry();
      await tr.settle();
      expect(tr.failing, isFalse);
      expect(live.lines.map((l) => l.translation), [
        'ja:Dạ vâng ạ',
        'ja:Em hiểu rồi',
      ]);
      tr.close();
    });

    testWidgets('a download that never ends does not hold up the next', (
      tester,
    ) async {
      engine.have.removeAll(['vi', 'ja']);
      final packs = TranslatePacks.instance;
      await packs.refresh();
      engine.slow = Completer();
      unawaited(packs.get(['vi', 'ja']));
      await tester.pump();
      expect(packs.loading, 'vi');
      engine.slow = null;
      await tester.pump(TranslatePacks.loadLimit);
      await tester.pump();
      expect(packs.loading, isNull);
      expect(packs.failed, {'vi'});
      expect(packs.has('ja'), isTrue);
    });

    testWidgets('a call that never answers does not hold up the next', (
      tester,
    ) async {
      await TranslatePacks.instance.refresh();
      engine.hang = true;
      tr = start();
      live.lines.add(_seg('Dạ vâng ạ'));
      tr.again();
      await tester.pump();
      expect(tr.waitOf(live.lines.first), LineWait.pending);
      engine.hang = false;
      live.lines.add(_seg('Em hiểu rồi', 3));
      tr.again();
      await tester.pump(LiveTranslator.lineLimit);
      await tester.pump();
      expect(live.lines.first.translation, 'ja:Dạ vâng ạ');
      expect(live.lines.last.translation, 'ja:Em hiểu rồi');
      tr.close();
    });

    test('a corrected term changes the lines that hold it', () async {
      tr = start();
      say('Mười kỹ sư cầu nối');
      await tr.settle();
      expect(live.lines.single.translation, 'ja:Mười kỹ sư cầu nối');
      terms = [ses];
      tr.again(word: 'kỹ sư cầu nối');
      await tr.settle();
      expect(live.lines.single.translation, 'ja:Mười ブリッジSE');
      tr.close();
    });
  });

  test('a translation is saved with the line', () {
    final s = _seg('はい').withTranslation('Vâng', lang: 'ja', doubt: true);
    final r = Segment.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );
    expect((r.translation, r.lang, r.translationDoubt), ('Vâng', 'ja', true));
    expect(_seg('x').toJson().keys, isNot(contains('tr')));
  });

  group('glossary screen', () {
    late Directory dir;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('mn_terms');
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    testWidgets('add, delete and take back', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: TermPairsScreen()));
      await tester.tap(find.byKey(const ValueKey('term_add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('term_word_0')),
        'phái cử',
      );
      await tester.enterText(find.byKey(const ValueKey('term_word_1')), '派遣');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('term_save')));
      await tester.pumpAndSettle();
      expect(savedPairs(), hasLength(1));
      expect(find.text('派遣'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(savedPairs(), isEmpty);
      await tester.tap(find.byType(SnackBarAction));
      await tester.pumpAndSettle();
      expect(savedPairs(), hasLength(1));
    });

    testWidgets('terms already there are not ticked', (tester) async {
      await savePairs([ses]);
      List<TermPair>? got;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () async => got = await Navigator.of(c).push(
                MaterialPageRoute(
                  builder: (_) => TermImportScreen(
                    table: readPairTable(
                      'vi,ja\nkỹ sư cầu nối,橋\nphái cử,派遣\n',
                    ),
                  ),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value),
        [false, true],
      );
      await tester.tap(find.byKey(const ValueKey('term_import_add')));
      await tester.pumpAndSettle();
      expect(got!.single['ja'], '派遣');
    });

    test('words to tap', () {
      expect(tapWords('Mười kỹ sư.'), ['Mười', 'kỹ', 'sư']);
      expect(tapWords('ブリッジSEを派遣'), ['ブリッジ', 'SE', 'を', '派遣']);
    });
  });

  group('switch and notice', () {
    final notice = find.byKey(const ValueKey('translate_notice_ok'));
    final toggle = find.byKey(const ValueKey('translate_switch'));

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: LanguagePacksScreen()));
      await tester.pump();
    }

    testWidgets('in the language packs: remembered, notice opens by itself', (
      tester,
    ) async {
      await open(tester);
      // No button for something that is off.
      expect(find.byType(TranslateNoticeButton), findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(notice, findsOneWidget);
      expect(
        find.textContaining('không chịu trách nhiệm về nội dung bản dịch'),
        findsOneWidget,
      );
      await tester.tap(notice);
      await tester.pumpAndSettle();
      await Settings.instance.load();
      expect(Settings.instance.liveTranslate, isTrue);
      // It comes back each time, until told not to.
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(notice, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('translate_notice_hide')));
      await tester.pumpAndSettle();
      await tester.tap(notice);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      // Google is still named, and the button still opens the notice.
      expect(find.byType(GoogleAttribution), findsOneWidget);
      await tester.tap(find.byType(TranslateNoticeButton));
      await tester.pumpAndSettle();
      expect(notice, findsOneWidget);
    });

    test('on from the start, but off stays off', () async {
      Settings.instance.liveTranslate = fromStart;
      await Settings.instance.load();
      expect(Settings.instance.liveTranslate, isTrue);
      await Settings.instance.setBool('liveTranslate', false);
      Settings.instance.liveTranslate = fromStart;
      await Settings.instance.load();
      expect(Settings.instance.liveTranslate, isFalse);
    });

    testWidgets('with the interface in the language of the phone', (
      tester,
    ) async {
      await Settings.instance.set('uiLang', 'system');
      Settings.instance.liveTranslate = true;
      await open(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        translateReader(Settings.instance),
        Settings.instance.effectiveUiLang,
      );
      // The packs below it can be reached.
      await tester.scrollUntilVisible(find.byType(FilledButton).last, 300);
    });

    testWidgets('missing packs are offered with their size', (tester) async {
      Settings.instance
        ..liveTranslate = true
        ..quickLang = 'vi+ja';
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TranslatePackTip())),
      );
      await tester.pumpAndSettle();
      final get = find.byKey(const ValueKey('translate_pack_get'));
      expect(find.textContaining('Tiếng Việt, 日本語'), findsOneWidget);
      expect(find.textContaining('100 MB'), findsOneWidget);
      expect(engine.got, isEmpty);
      await tester.tap(get);
      await tester.pumpAndSettle();
      expect(engine.got, ['vi', 'ja']);
      expect(get, findsNothing);
    });

    testWidgets(
      'on a small phone with large text the offer can be put off from home',
      (tester) async {
        await tester.runAsync(() async {
          // The test font is far wider than the phone's.
          final root = Platform.environment['FLUTTER_ROOT'];
          final roboto = File(
            '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
          );
          final bytes = await roboto.readAsBytes();
          for (final f in ['Roboto', 'FlutterTest']) {
            await (FontLoader(
              f,
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
          }
        });
        Settings.instance
          ..liveTranslate = true
          ..quickLang = 'vi+ja';
        final dir = Directory.systemTemp.createTempSync('mn_home');
        addTearDown(() => dir.deleteSync(recursive: true));
        MeetingStore.instance.useRoot(dir);
        ProjectStore.instance.dirOverride = dir;
        addTearDown(() => ProjectStore.instance.dirOverride = null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (call) async => dir.path,
            );
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        final card = find.byKey(const ValueKey('translate_pack_card'));
        final later = find.descendant(of: card, matching: find.text('Để sau'));
        expect(later.hitTestable(), findsOneWidget);
        await tester.tap(later);
        await tester.pump(const Duration(milliseconds: 500));
        expect(card, findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('no offer before the terms are accepted', (tester) async {
      Settings.instance
        ..legalAccepted = 0
        ..liveTranslate = true;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TranslatePackTip())),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('translate_pack_card')), findsNothing);
    });

    testWidgets('put off, the offer goes; translation off, there is none', (
      tester,
    ) async {
      Settings.instance.liveTranslate = true;
      const tip = MaterialApp(home: Scaffold(body: TranslatePackTip()));
      await tester.pumpWidget(tip);
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('translate_pack_card'));
      expect(card, findsOneWidget);
      await Settings.instance.setBool('liveTranslate', false);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      await Settings.instance.setBool('liveTranslate', true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Để sau'));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(tip);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('not offered where the device cannot translate', (
      tester,
    ) async {
      TranslateEngine.instance = MlKitEngine();
      await open(tester);
      expect(toggle, findsNothing);
      expect(find.byType(GoogleAttribution), findsNothing);
    }, skip: Platform.isAndroid);
  });

  group('while recording', () {
    late Directory dir;
    late _FakeMic mic;
    _FakeLive? session;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('mn_tr');
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
      RecordPlatform.instance = mic = _FakeMic();
      KeepAlive.instance = KeepAlive(NoServiceBackend());
      SystemAudio.instance.supportedForTest = false;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
      session = null;
      RecordScreen.connectForTest = (
        provider,
        key, {
        language = 'auto',
        terms = const [],
      }) => session = _FakeLive();
      await Settings.instance.set('liveStt', 'gemini');
      await Settings.instance.setKey(ApiKey.gemini, 'k');
    });
    tearDown(() async {
      RecordScreen.connectForTest = null;
      SystemAudio.instance.supportedForTest = null;
      RecordScreen.activeId = null;
      await Settings.instance.setKey(ApiKey.gemini, '');
      dir.deleteSync(recursive: true);
    });

    final voice = Uint8List.view(
      Int16List.fromList([
        for (var i = 0; i < 1600; i++) i % 80 < 40 ? 6000 : -6000,
      ]).buffer,
    );
    Future<void> settle(WidgetTester tester, [int ms = 400]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        mic.sound.add(voice);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(
      WidgetTester tester,
      Size size, {
      String lang = 'vi+ja',
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: RecordScreen(
            setup: RecordSetup(
              meetingType: 'general',
              meetingLang: lang,
              outputLang: 'vi',
              source: 'mic',
            ),
          ),
        ),
      );
      for (var i = 0; i < 40 && session?.onFinal == null; i++) {
        await settle(tester, 100);
      }
      await settle(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }

    final button = find.byKey(const ValueKey('rec_translate'));

    testWidgets('on and off with one tap, the original always there', (
      tester,
    ) async {
      engine.have.addAll(['vi', 'ja']);
      await open(tester, const Size(320, 568));
      session!.onFinal!([_seg('はい、分かりました')]);
      await settle(tester);
      expect(find.byType(TranslationLine), findsNothing);
      expect(find.byType(GoogleAttribution), findsNothing);
      await tester.tap(button);
      await settle(tester, 600);
      expect(Settings.instance.liveTranslate, isTrue);
      await tester.tap(find.byKey(const ValueKey('translate_notice_ok')));
      await settle(tester, 600);
      // What was already said is translated too.
      expect(find.byType(TranslationLine), findsOneWidget);
      expect(find.textContaining('vi:はい', findRichText: true), findsOneWidget);
      expect(
        find.textContaining(RegExp('^.?はい、分'), findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(GoogleAttribution), findsOneWidget);
      expect(find.byType(TranslateNoticeButton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(button);
      await settle(tester);
      expect(find.byType(TranslationLine), findsNothing);
      expect(find.byType(GoogleAttribution), findsNothing);
      expect(Settings.instance.liveTranslate, isFalse);
      await close(tester);
    });

    testWidgets('Soniox: the translation runs along with the voice', (
      tester,
    ) async {
      final s = Settings.instance;
      final plan = s.plan;
      await s.set('plan', 'paid');
      await s.setKey(ApiKey.soniox, 'k');
      await s.set('liveStt', 'soniox');
      await s.set('translateBy', 'live');
      addTearDown(() async {
        await s.set('translateBy', 'device');
        await s.setKey(ApiKey.soniox, '');
        await s.set('plan', plan);
      });
      applyTranslateEngine();
      final made = <_FakeSoniox>[];
      RecordScreen.connectForTest =
          (provider, key, {language = 'auto', terms = const []}) {
            made.add(_FakeSoniox());
            return made.last;
          };
      await open(tester, const Size(320, 568));
      await settle(tester, 1000);
      // Off: nothing is asked for, nor paid.
      expect(made.last.translate, isNull);
      await tester.tap(button);
      await settle(tester, 600);
      final ok = find.byKey(const ValueKey('translate_notice_ok'));
      if (ok.evaluate().isNotEmpty) await tester.tap(ok);
      await settle(tester, 1500);
      expect(made.last.translate, isNotNull);
      made.last.handle({
        'tokens': [
          {
            'text': '明日の',
            'start_ms': 0,
            'end_ms': 400,
            'is_final': false,
            'speaker': '1',
            'language': 'ja',
          },
          {
            'text': 'Ngày mai',
            'is_final': false,
            'translation_status': 'translation',
            'language': 'vi',
          },
        ],
      });
      await settle(tester);
      expect(
        find.textContaining('Ngày mai', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(button);
      await settle(tester, 1500);
      expect(made.last.translate, isNull);
      await close(tester);
    });

    testWidgets('one button splits side by side, then top and bottom', (
      tester,
    ) async {
      engine.have.addAll(['vi', 'ja']);
      await Settings.instance.setBool('liveTranslate', true);
      await open(tester, const Size(320, 568));
      session!.onFinal!([_seg('はい、分かりました')]);
      await settle(tester);
      final split = find.byKey(const ValueKey('rec_split'));
      final said = find.textContaining(RegExp('^.?はい、分'), findRichText: true);
      final done = find.textContaining('vi:はい', findRichText: true);
      expect(
        find.descendant(of: split, matching: find.byType(Text)),
        findsNothing,
      );
      double left(Finder f) => tester.getTopLeft(f).dx;
      double top(Finder f) => tester.getTopLeft(f).dy;

      await tester.tap(split);
      await settle(tester);
      expect(Settings.instance.liveSplit, 'columns');
      expect(left(said), lessThan(160));
      expect(left(done), greaterThan(160));
      expect((top(said) - top(done)).abs(), lessThan(2));
      expect(find.byType(GoogleAttribution), findsOneWidget);

      await tester.tap(split);
      await settle(tester, 600);
      expect(Settings.instance.liveSplit, 'rows');
      final badge = find.byType(GoogleAttribution);
      expect(badge, findsOneWidget);
      expect(top(said), lessThan(top(badge)));
      expect(top(done), greaterThan(top(badge)));
      // Both halves clear of the buttons.
      expect(
        tester.getBottomLeft(done).dy,
        lessThan(top(find.byKey(const ValueKey('live_controls')))),
      );
      expect(tester.takeException(), isNull);

      // Off with the translation, back with it; remembered.
      await tester.tap(button);
      await settle(tester);
      expect(split, findsNothing);
      expect(find.byKey(const ValueKey('live_translated')), findsNothing);
      await Settings.instance.setBool('liveTranslate', true);
      await settle(tester);
      expect(find.byKey(const ValueKey('live_translated')), findsOneWidget);
      await tester.tap(split);
      await settle(tester);
      expect(Settings.instance.liveSplit, 'off');
      expect(find.byKey(const ValueKey('live_translated')), findsNothing);
      await close(tester);
    });

    testWidgets('draft words keep to the left half', (tester) async {
      engine.have.addAll(['vi', 'ja']);
      await Settings.instance.setBool('liveTranslate', true);
      await Settings.instance.set('liveSplit', 'columns');
      addTearDown(() => Settings.instance.liveSplit = 'off');
      await open(tester, const Size(360, 700));
      session!.onInterim!('Hôm nay mình bàn về lịch phái cử kỹ sư sang Nhật');
      await settle(tester);
      final draft = find.textContaining('Hôm nay mình');
      expect(draft, findsOneWidget);
      expect(tester.getTopRight(draft).dx, lessThan(180));
      await Settings.instance.set('liveSplit', 'rows');
      await settle(tester);
      expect(draft, findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    final card = find.byKey(const ValueKey('translate_pack_card'));
    final here = find.byKey(const ValueKey('translate_here'));
    final get = find.byKey(const ValueKey('translate_pack_get'));
    final retry = find.byKey(const ValueKey('translate_retry'));

    /// Nothing is wider than its half, and the translation half is not empty.
    void inPlace(WidgetTester tester, String split, Finder what) {
      expect(what, findsOneWidget);
      final box = tester.getRect(what);
      if (split == 'columns') expect(box.left, greaterThanOrEqualTo(160));
      if (split == 'rows') {
        expect(
          box.top,
          greaterThan(tester.getTopLeft(find.byType(GoogleAttribution)).dy),
        );
      }
      expect(tester.takeException(), isNull);
    }

    for (final split in ['off', 'columns', 'rows']) {
      testWidgets('$split: what is missing is said in place, one tap puts it '
          'right', (tester) async {
        await Settings.instance.setBool('liveTranslate', true);
        await Settings.instance.set('liveSplit', split);
        addTearDown(() => Settings.instance.liveSplit = 'off');
        engine.slow = Completer();
        addTearDown(() => TranslatePacks.instance.offline = false);
        await open(tester, const Size(320, 640));
        // Before anything was said, and after.
        inPlace(tester, split, card);
        session!.onFinal!([_seg('はい、分かりました')]);
        await settle(tester);
        inPlace(tester, split, card);
        expect(find.textContaining('100 MB'), findsOneWidget);

        await tester.ensureVisible(get);
        await tester.tap(get);
        await settle(tester);
        inPlace(tester, split, find.byType(LinearProgressIndicator));
        TranslatePacks.instance.netChanged([ConnectivityResult.none]);
        await settle(tester);
        expect(find.textContaining('không có mạng'), findsOneWidget);
        inPlace(tester, split, card);

        // The download gave up: said, and fetched again once on Wi-Fi.
        engine.online = false;
        engine.slow!.complete();
        await settle(tester);
        inPlace(tester, split, card);
        expect(get, findsOneWidget);
        engine.online = true;
        TranslatePacks.instance.netChanged([ConnectivityResult.wifi]);
        await settle(tester, 800);
        expect(engine.got, ['vi', 'ja']);
        expect(card, findsNothing);
        expect(
          find.textContaining('vi:はい', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await close(tester);
      });

      testWidgets('$split: packs unknown, then lines that fail', (
        tester,
      ) async {
        engine
          ..have.addAll(['vi', 'ja'])
          ..broken = true;
        await Settings.instance.setBool('liveTranslate', true);
        await Settings.instance.set('liveSplit', split);
        addTearDown(() => Settings.instance.liveSplit = 'off');
        await open(tester, const Size(320, 640));
        inPlace(tester, split, retry);
        engine
          ..broken = false
          ..answer = (_, _, _) => throw Exception('no model');
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await settle(tester);
        expect(card, findsNothing);
        if (split != 'off') inPlace(tester, split, here);

        // One line: said at the line. Two: something is wrong.
        session!.onFinal!([_seg('はい、分かりました')]);
        await settle(tester);
        final line = find.byKey(const ValueKey('translate_line_retry'));
        inPlace(tester, split, line);
        session!.onFinal!([_seg('Em hiểu rồi', 3)]);
        await settle(tester);
        inPlace(tester, split, card);
        engine.answer = null;
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await settle(tester);
        expect(card, findsNothing);
        expect(line, findsNothing);
        expect(
          find.textContaining('vi:はい', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await close(tester);
      });

      testWidgets('$split: one language only, nothing to translate', (
        tester,
      ) async {
        engine.have.addAll(['vi', 'ja']);
        await Settings.instance.setBool('liveTranslate', true);
        // Someone who reads and speaks only English.
        Settings.instance
          ..translateTo = 'en'
          ..mixLang = 'en';
        addTearDown(() => Settings.instance.mixLang = 'vi+ja');
        await Settings.instance.set('liveSplit', split);
        addTearDown(() => Settings.instance.liveSplit = 'off');
        await open(tester, const Size(320, 640), lang: 'en');
        final pick = find.byKey(const ValueKey('translate_pick'));
        inPlace(tester, split, pick);
        await tester.ensureVisible(pick);
        await tester.tap(pick);
        await settle(tester, 600);
        await tester.tap(find.text('日本語').last);
        await settle(tester, 600);
        expect(Settings.instance.translateTo, 'ja');
        expect(card, findsNothing);
        session!.onFinal!([_seg('we agree')]);
        await settle(tester);
        expect(
          find.textContaining('ja:we agree', findRichText: true),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }

    testWidgets('who does not want it turns it off there', (tester) async {
      await Settings.instance.setBool('liveTranslate', true);
      await Settings.instance.set('liveSplit', 'columns');
      addTearDown(() => Settings.instance.liveSplit = 'off');
      await open(tester, const Size(320, 640));
      final off = find.byKey(const ValueKey('translate_guide_off'));
      await tester.ensureVisible(off);
      await tester.tap(off);
      await settle(tester);
      expect(Settings.instance.liveTranslate, isFalse);
      expect(card, findsNothing);
      expect(find.byType(GoogleAttribution), findsNothing);
      await close(tester);
    });

    testWidgets('a line of numbers stands on both sides', (tester) async {
      engine.have.addAll(['vi', 'ja']);
      await Settings.instance.setBool('liveTranslate', true);
      await Settings.instance.set('liveSplit', 'columns');
      addTearDown(() => Settings.instance.liveSplit = 'off');
      await open(tester, const Size(320, 640));
      session!.onFinal!([_seg('123')]);
      await settle(tester);
      expect(find.text('123'), findsWidgets);
      expect(
        tester.getTopLeft(find.text('123').last).dx,
        greaterThanOrEqualTo(160),
      );
      // A language that is not one of the meeting's, and a sentence going on.
      session!.onFinal!([_seg('네, 알겠습니다', 3)]);
      session!.onInterim!('Hôm nay');
      await settle(tester);
      expect(
        find.byKey(const ValueKey('translate_line_unknown')),
        findsOneWidget,
      );
      expect(tester.getTopLeft(find.text('…')).dx, greaterThanOrEqualTo(160));
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('the settings say what is missing, then that it is ready', (
      tester,
    ) async {
      await Settings.instance.setBool('liveTranslate', true);
      await open(tester, const Size(360, 700));
      await tester.tap(find.byKey(const ValueKey('translate_settings')));
      await settle(tester, 600);
      final sheet = find.byType(TranslateSettings);
      final ready = find.byKey(const ValueKey('translate_ready'));
      expect(find.descendant(of: sheet, matching: card), findsOneWidget);
      expect(ready, findsNothing);
      await tester.tap(find.descendant(of: sheet, matching: get));
      await settle(tester, 600);
      expect(ready, findsOneWidget);
      expect(card, findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('first time: nothing runs before the notice, which has the '
        'packs', (tester) async {
      Settings.instance
        ..liveTranslate = true
        ..translateNoticeSeen = false;
      await open(tester, const Size(320, 568));
      session!.onFinal!([_seg('はい、分かりました')]);
      await settle(tester);
      expect(find.byKey(const ValueKey('translate_notice_ok')), findsOneWidget);
      expect(engine.looked, 0);
      expect(engine.asked, isEmpty);
      final get = find.byKey(const ValueKey('translate_notice_get'));
      await tester.ensureVisible(get);
      await tester.tap(get);
      await settle(tester, 800);
      expect(engine.got, ['vi', 'ja']);
      expect(find.byType(TranslationLine), findsOneWidget);
      expect(Settings.instance.translateNoticeSeen, isTrue);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('turned off in the first notice, it stays off', (tester) async {
      Settings.instance
        ..liveTranslate = true
        ..translateNoticeSeen = false;
      await open(tester, const Size(320, 568));
      await tester.tap(find.byKey(const ValueKey('translate_notice_off')));
      await settle(tester, 800);
      expect(Settings.instance.liveTranslate, isFalse);
      expect(find.byType(GoogleAttribution), findsNothing);
      expect(engine.looked, 0);
      await close(tester);
    });

    testWidgets('translates with the interface in the language of the phone', (
      tester,
    ) async {
      engine.have.addAll(['vi', 'ja']);
      await Settings.instance.set('uiLang', 'system');
      await Settings.instance.setBool('liveTranslate', true);
      await open(tester, const Size(360, 700));
      session!.onFinal!([_seg('はい、分かりました')]);
      await settle(tester);
      expect(
        find.textContaining(
          '${Settings.instance.effectiveUiLang}:はい',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('translate_settings')));
      await settle(tester, 600);
      expect(find.byKey(const ValueKey('translate_to')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('left on, the next recording starts with it', (tester) async {
      engine.have.addAll(['vi', 'ja']);
      await Settings.instance.setBool('liveTranslate', true);
      await open(tester, const Size(360, 700));
      session!.onFinal!([_seg('Mười kỹ sư cầu nối')]);
      await settle(tester);
      expect(find.byType(TranslationLine), findsOneWidget);
      // Nothing opens by itself: the user turned nothing on now.
      expect(find.byKey(const ValueKey('translate_notice_ok')), findsNothing);

      // A wrong word is fixed by tapping it.
      await tester.tap(find.byType(TranslationLine));
      await settle(tester, 600);
      for (final w in ['kỹ', 'sư', 'cầu', 'nối']) {
        await tester.tap(find.widgetWithText(FilterChip, w));
        await settle(tester, 200);
      }
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('term_fix_as')))
            .controller!
            .text,
        'ja:kỹ sư cầu nối',
      );
      await tester.enterText(
        find.byKey(const ValueKey('term_fix_as')),
        'ブリッジSE',
      );
      await settle(tester, 200);
      await tester.tap(find.byKey(const ValueKey('term_fix_save')));
      await settle(tester, 600);
      expect(savedPairs().single['ja'], 'ブリッジSE');
      expect(
        find.textContaining('ja:Mười ブリッジSE', findRichText: true),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });
}
