import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/read_aloud_screen.dart';
import 'package:meetnote/services/read_aloud.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Hears implements SpeechToText {
  _Hears(this.text);
  String text;
  List<String>? keyterms;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    this.keyterms = keyterms;
    return [Segment(speaker: 'A', text: text, start: 0, end: 5)];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<(String?, bool)> hear(String lang, List<String> terms, String heard) => [
    for (final h in compareReading(lang, terms, heard)) (h.heard, h.right),
  ];

  test('every language has a sentence that reads back right', () {
    const terms = ['MeetNote', 'Sao Mai', 'KPI'];
    for (final lang in languageCodes) {
      expect(canReadAloud(lang), isTrue, reason: lang);
      for (var n = 1; n <= 3; n++) {
        final some = terms.take(n).toList();
        final h = compareReading(lang, some, readingSentence(lang, some));
        expect(h.every((x) => x.right), isTrue, reason: '$lang $n');
      }
    }
  });

  test('finds what was written instead of a term', () {
    expect(
      hear(
        'vi',
        ['MeetNote', 'Sao Mai', 'G-SS'],
        'hôm nay chúng ta trao đổi về mít nốt tiếp theo là sao mai '
            'tiếp theo là gờ ét ét và các việc cần làm',
      ),
      [('mít nốt', false), ('sao mai', true), ('gờ ét ét', false)],
    );
    expect(hear('ja', ['御社名', '佐藤商事'], '今日の議題は恩社名、それから砂糖商事について話し合います。'), [
      ('恩社名', false),
      ('砂糖商事', false),
    ]);
  });

  test('is not sure when the words around the term were misheard', () {
    expect(
      hear('vi', ['MeetNote'], 'hôm nay chúng ta trao đổi vê mít nốt và các'),
      [(null, false)],
    );
    expect(hear('en', ['MeetNote'], ''), [(null, false)]);
    // The term was left out.
    expect(
      hear('en', ['MeetNote'], 'today we will talk about and the next steps'),
      [(null, false)],
    );
  });

  test('a single short word is not ticked by itself', () {
    expect(const HeardTerm('An', 'ăn').common, isTrue);
    expect(const HeardTerm('MeetNote', 'mít nốt').common, isFalse);
    expect(const HeardTerm('佐藤', '砂糖').common, isTrue);
    expect(const HeardTerm('MeetNote', 'meet note').fixable, isFalse);
    expect(const HeardTerm('MeetNote', '123').fixable, isFalse);
  });

  late Directory support;
  final store = ReadAloud.instance;

  Future<void> start([Map<String, Object> prefs = const {}]) async {
    support = await Directory.systemTemp.createTemp('read');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (c) async => c.method == 'getApplicationSupportDirectory'
              ? support.path
              : '${support.path}/documents',
        );
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'glossary': 'MeetNote = ứng dụng\nSao Mai',
      'learnedFixes': '{}',
      'autoGlossary': true,
      ...prefs,
    });
    await Settings.instance.load();
    store.reset();
  }

  Future<Reading> read() async {
    final path = await store.newPath();
    await File(path).writeAsString('sound');
    return store.add('vi', ['MeetNote', 'Sao Mai'], path);
  }

  test('keeps the recording apart from the meetings, and deletes it', () async {
    await start();
    final r = await read();
    final f = File('${support.path}/read_aloud/${r.file}');
    expect(f.existsSync(), isTrue);
    store.reset();
    await store.load();
    expect(store.readings.single.terms, ['MeetNote', 'Sao Mai']);
    await store.clear();
    expect(f.existsSync(), isFalse);
    await store.load();
    expect(store.readings, isEmpty);
    // Android's backup leaves the folder out, in each of its rules.
    int rules(String name) => '<exclude domain="file" path="read_aloud/" />'
        .allMatches(
          File('android/app/src/main/res/xml/$name.xml').readAsStringSync(),
        )
        .length;
    expect(rules('backup_rules'), 1);
    expect(rules('data_extraction_rules'), 2);
  });

  test('a saved correction is counted in when checked again', () async {
    await start();
    final stt = _Hears(
      'hôm nay chúng ta trao đổi về mít nốt tiếp theo là sao mai '
      'và các việc cần làm',
    );
    ReadAloud.recognizer = (_) async => stt;
    final r = await read();
    final first = await store.check(r);
    expect([for (final h in first) h.right], [false, true]);
    expect(stt.keyterms, ['MeetNote', 'Sao Mai']);
    await Settings.instance.learnFix(first.first.heard!, 'MeetNote');
    expect((await store.check(r)).every((h) => h.right), isTrue);
  });

  Future<void> show(WidgetTester tester, Widget w, [double scale = 1]) async {
    tester.view.physicalSize = const Size(960, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: w,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('only ticked words join the dictionary, which is turned on', (
    tester,
  ) async {
    await tester.runAsync(() => start({'autoGlossary': false}));
    await show(
      tester,
      const Scaffold(
        body: ReadingResult([
          HeardTerm('MeetNote', 'mít nốt'),
          HeardTerm('An', 'ăn'),
          HeardTerm('Sao Mai', 'sao mai'),
          HeardTerm('G-SS', null),
        ]),
      ),
    );
    expect(find.text('Nhận đúng 1/4 từ'), findsOneWidget);
    expect(find.text(t('read_unclear')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('read_save')));
    await tester.pumpAndSettle();
    expect(Settings.instance.learnedFixes, {'mít nốt': 'MeetNote'});
    expect(Settings.instance.autoGlossary, isTrue);
  });

  testWidgets('a new word is kept and shown in the sentence to read', (
    tester,
  ) async {
    await tester.runAsync(start);
    await show(tester, const ReadAloudScreen());
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('read_add')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextField), 'Hải Đăng');
    await tester.tap(find.byKey(const ValueKey('read_add')));
    await tester.pump(const Duration(seconds: 1));
    expect(Settings.instance.glossary, endsWith('Sao Mai\nHải Đăng'));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('read_sentence')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('read_sentence'))).data,
      contains('Hải Đăng'),
    );
  });

  testWidgets('fits a narrow phone with large text in every language', (
    tester,
  ) async {
    for (final lang in languageCodes) {
      await tester.runAsync(() => start({'uiLang': lang}));
      await tester.runAsync(read);
      await show(tester, const ReadAloudScreen(), 1.3);
      expect(tester.takeException(), isNull, reason: lang);
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: lang);
    }
  });
}
