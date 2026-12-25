import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/screens/lang_board.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    final s = Settings.instance;
    s
      ..quickLang = 'vi'
      ..mixLang = 'vi+ja';
    await s.load();
  });

  test('the quick switch goes back and forth between the two languages', () {
    final s = Settings.instance;
    expect([s.quickLangA, s.quickLangB], ['vi', 'ja']);
    expect(s.quickNext('vi'), 'ja');
    expect(s.quickNext('ja'), 'vi');
    // From any other language (e.g. auto) it goes to the first one.
    expect(s.quickNext('auto'), 'vi');
  });

  /// The home button on a phone [width] wide, next to a record button.
  Future<void> open(WidgetTester tester, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          floatingActionButton: Builder(
            builder: (context) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ListenableBuilder(
                    listenable: Settings.instance,
                    builder: (_, _) => LangBoardButton(
                      current: Settings.instance.quickLang,
                      onPressed: () => showLangBoard(context),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FloatingActionButton.extended(
                  onPressed: () {},
                  label: const Text('Ghi âm'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(LangBoardButton));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey('board-$key'));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  testWidgets('one to five languages are ticked, each saved at once', (
    tester,
  ) async {
    final s = Settings.instance;
    await open(tester, width: 320);
    await tap(tester, 'ja');
    expect(s.quickLang, 'vi+ja');
    for (final c in ['ko', 'en', 'zh']) {
      await tap(tester, c);
    }
    expect(s.quickLang, 'vi+ja+en+ko+zh');
    expect(s.mixLang, s.quickLang);
    expect(find.text('5/5'), findsOneWidget);
    // Five are enough: a sixth cannot be added until one is taken out.
    await tap(tester, 'de');
    expect(s.quickLang, 'vi+ja+en+ko+zh');
    await tap(tester, 'zh');
    await tap(tester, 'de');
    expect(s.quickLang, 'vi+ja+en+ko+de');

    await tap(tester, 'done');
    expect(find.byType(LangBoard), findsNothing);
    expect(find.text('VI+JA+EN+KO+DE'), findsOneWidget);
    await s.load();
    expect(s.quickLang, 'vi+ja+en+ko+de');
  });

  testWidgets('with nothing ticked the last choice stays in use', (
    tester,
  ) async {
    final s = Settings.instance;
    await open(tester);
    await tap(tester, 'vi');
    expect(s.quickLang, 'vi');
    expect(find.text('Tích ít nhất 1 ngôn ngữ'), findsOneWidget);
    await tap(tester, 'done');
    expect(find.byType(LangBoard), findsOneWidget);
    await tap(tester, 'ja');
    expect(s.quickLang, 'ja');
    // One language is no mix: the mix last chosen is kept.
    expect(s.mixLang, 'vi+ja');
  });

  testWidgets('the other languages open below, by themselves when ticked', (
    tester,
  ) async {
    final s = Settings.instance;
    await open(tester);
    expect(find.byKey(const ValueKey('board-fr')), findsNothing);
    await tap(tester, 'more');
    for (final l in extraMeetingLanguages) {
      expect(find.byKey(ValueKey('board-${l.code}')), findsOneWidget);
    }
    await tap(tester, 'fr');
    expect(s.quickLang, 'vi+fr');
    await tap(tester, 'done');
    await tester.tap(find.byType(LangBoardButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board-fr')), findsOneWidget);
  });

  testWidgets('automatic detection stays until a language is ticked', (
    tester,
  ) async {
    final s = Settings.instance;
    await s.set('quickLang', 'auto');
    await open(tester);
    expect(find.text('0/5'), findsOneWidget);
    await tap(tester, 'done');
    expect(s.quickLang, 'auto');
    await tester.tap(find.byType(LangBoardButton));
    await tester.pumpAndSettle();
    await tap(tester, 'en');
    expect(s.quickLang, 'en');
  });
}
