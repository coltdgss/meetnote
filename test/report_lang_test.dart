import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/services/ai_prompts.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/screens/lang_board.dart';
import 'package:meetnote/screens/out_lang_picker.dart';
import 'package:meetnote/services/ask.dart';
import 'package:meetnote/services/exec_report.dart';
import 'package:meetnote/services/follow_up.dart';
import 'package:meetnote/services/memo.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/translate.dart';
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
    await Settings.instance.load();
  });

  /// Runs [pick] behind a button; the answer is in the list afterwards.
  Future<List<String?>> open(
    WidgetTester tester,
    Future<String?> Function(BuildContext) pick,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final got = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => got.add(await pick(context)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return got;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  test('Vietnamese + Japanese keeps the code saved before', () {
    expect(reportCode(['ja', 'vi']), 'both');
    expect(reportCode(['en', 'ja']), 'ja+en');
    expect(reportCode(['ko']), 'ko');
    expect(reportCode([]), 'meeting');
    expect(reportLangs('both'), ['vi', 'ja']);
    expect(reportLangs('ja+en'), ['ja', 'en']);
    expect(reportLangs('meeting'), isEmpty);
    expect(isReportLang('meeting'), isTrue);
    expect(isReportLang('xx'), isFalse);
    expect(reportLangName('ja+en'), 'Song ngữ: 日本語 + English');
    expect(reportLangName('both'), 'Song ngữ: Tiếng Việt + 日本語');
  });

  test('every prompt asks for both languages of the pair', () {
    for (final p in [
      analysisSystemPrompt('ja+en'),
      aiPrompt(aiReports.first, 'ja+en', uiLang: 'en'),
      execSystemPrompt('ja+en'),
      askSystemPrompt('ja+en'),
      followUpSystem('ja+en'),
      memoSystemPrompt('ja+en', hasPrevious: false),
      translateSystemPrompt('ja+en'),
    ]) {
      expect(p, matches(RegExp(r'Japanese[^\n]*\n?[^\n]*English')));
      expect(p, isNot(contains('in Vietnamese')));
    }
    expect(
      aiPrompt(aiReports.first, 'ja+en'),
      contains('日本語, mỗi đoạn kèm bản English'),
    );
    expect(
      analysisSystemPrompt('both'),
      contains(
        'in Vietnamese, then a line break, then the same text in Japanese.',
      ),
    );
  });

  test('headings of a document come in both languages', () {
    expect(inDocLang('ja+en', () => t('summary')), '要約 / Summary');
    expect(memoLabels('ja+en')['todo_cols']!.split('|').length, 5);
    expect(
      memoLabels('en+ko')['conclusion'],
      '${memoLabels('en')['conclusion']} / 결론',
    );
    // Thai has no headings of its own: the other language's are used.
    expect(inDocLang('en+th', () => t('summary')), 'Summary');
  });

  testWidgets('any two languages can be ticked for a report', (tester) async {
    final got = await open(tester, (c) => pickReportLang(c, 'meeting'));
    expect(find.text('0/2'), findsOneWidget);
    // No headings or PDF fonts for the meeting-only languages.
    expect(find.byKey(const ValueKey('board-more')), findsNothing);
    await tap(tester, 'board-en');
    await tap(tester, 'board-ja');
    // Two are enough: a third cannot be added.
    await tap(tester, 'board-ko');
    expect(find.text('2/2'), findsOneWidget);
    await tap(tester, 'board-done');
    expect(got, ['ja+en']);
  });

  testWidgets('the report can go back to the language of the meeting', (
    tester,
  ) async {
    final got = await open(tester, (c) => pickReportLang(c, 'both'));
    expect(find.text('2/2'), findsOneWidget);
    await tap(tester, 'board-auto');
    expect(find.text('0/2'), findsOneWidget);
    await tap(tester, 'board-done');
    expect(got, ['meeting']);
  });

  testWidgets('a finished report can go out in any two languages', (
    tester,
  ) async {
    final got = await open(
      tester,
      (c) => pickOutLang(c, title: 'x', from: 'vi', saved: {'ja+en'}),
    );
    // A pair translated before is listed by itself.
    expect(find.byKey(const ValueKey('out-ja+en')), findsOneWidget);
    await tap(tester, 'out-+');
    expect(find.byKey(const ValueKey('board-auto')), findsNothing);
    await tap(tester, 'board-ko');
    await tap(tester, 'board-done');
    expect(got, ['vi+ko']);
  });
}
