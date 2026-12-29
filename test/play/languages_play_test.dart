/// Report languages and live translation in the commercial edition: one pair
/// of languages, and a question before the first recording. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/screens/lang_board.dart';
import 'package:meetnote/screens/translate_ui.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine implements TranslateEngine {
  @override
  bool get available => true;
  @override
  bool get streams => false;
  @override
  bool get byGoogle => true;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('nothing may reach Google: ${i.memberName}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  final s = Settings.instance;
  final before = TranslateEngine.instance;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    s.liveTranslate = false;
    await s.load();
    TranslateEngine.instance = _Engine();
  });
  tearDown(() => TranslateEngine.instance = before);

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) act, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 720),
            textScaler: TextScaler.linear(scale),
          ),
          child: Builder(
            builder: (c) =>
                TextButton(onPressed: () => act(c), child: const Text('open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('a report is in one language, or Vietnamese + Japanese', (
    tester,
  ) async {
    String? got;
    await open(tester, (c) async => got = await pickReportLang(c, 'en'));
    expect(find.text('1/2'), findsNothing);
    await tap(tester, 'board-ko'); // Takes the place of English.
    await tap(tester, 'board-done');
    expect(got, 'ko');

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tap(tester, 'board-vi');
    await tap(tester, 'board-ja');
    await tap(tester, 'board-done');
    expect(got, 'both');

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tap(tester, 'board-vi');
    await tap(tester, 'board-ja');
    await tap(tester, 'board-de');
    await tap(tester, 'board-done');
    expect(got, 'de');
  });

  test('another pair, brought by a backup, is written in its first one', () {
    expect(reportLangFor('ja+en', null), 'ja');
    expect(reportLangFor('both', 'ja'), 'both');
    expect(reportLangFor('meeting', 'ja+en'), 'meeting');
  });

  group('the question about live translation', () {
    testWidgets('comes once, and "no" keeps it off', (tester) async {
      await open(tester, askLiveTranslate);
      final off = find.byKey(const ValueKey('translate_ask_off'));
      final on = find.byKey(const ValueKey('translate_ask_on'));
      expect(tester.getSize(off), tester.getSize(on));
      expect(find.textContaining('technical data'), findsOneWidget);
      await tap(tester, 'translate_ask_off');
      expect(s.liveTranslate, isFalse);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(off, findsNothing);
      // Nor after a restart.
      s.translateAsked = false;
      await s.load();
      expect(s.translateAsked, isTrue);
    });

    testWidgets('turns it on only when asked to', (tester) async {
      await open(tester, askLiveTranslate);
      await tap(tester, 'translate_ask_on');
      expect(s.liveTranslate, isTrue);
    });

    testWidgets('leaving it counts as no', (tester) async {
      await open(tester, askLiveTranslate);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(s.liveTranslate, isFalse);
      expect(s.translateAsked, isTrue);
    });

    testWidgets('is not asked of somebody who chose before', (tester) async {
      await s.setBool('liveTranslate', false);
      await open(tester, askLiveTranslate);
      expect(find.byType(AlertDialog), findsNothing);
    });

    for (final lang in languageCodes) {
      testWidgets('fits a small phone with large text, $lang', (tester) async {
        s.uiLang = lang;
        await open(tester, askLiveTranslate, scale: 1.6);
        expect(tester.takeException(), isNull);
        // Both answers are in sight without scrolling.
        for (final key in ['translate_ask_off', 'translate_ask_on']) {
          final r = tester.getRect(find.byKey(ValueKey(key)));
          expect(r.bottom, lessThanOrEqualTo(720));
          expect(r.height, greaterThanOrEqualTo(48));
        }
        await tap(tester, 'translate_ask_on');
        expect(s.liveTranslate, isTrue);
      });
    }
  });
}
