/// The watermark and the report prompts in the commercial edition: only paid
/// Pro may turn the mark off, and two kinds of report are left out. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/ai_send.dart';
import 'package:meetnote/screens/plans_screen.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/ai_prompts.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/export_mark.dart';
import 'package:meetnote/services/my_prompts.dart';
import 'package:meetnote/services/share_ai.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlanState plan({
  required bool pro,
  bool trial = false,
  Duration left = const Duration(days: 20),
}) => PlanState(
  plan: pro ? 'pro' : 'free',
  limit: 450,
  used: 0,
  proMinutes: 450,
  trialMinutes: 120,
  subscription: pro
      ? Subscription(
          state: 'active',
          expiresAt: DateTime.now().add(left),
          autoRenew: true,
          trial: trial,
        )
      : null,
);

bool marked(List<int> docx) => ZipDecoder()
    .decodeBytes(docx)
    .files
    .any(
      (f) =>
          f.name == 'word/header1.xml' &&
          utf8.decode(f.content as List<int>).contains('string="Meet Note"'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  final s = Settings.instance;
  final account = Account.instance;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    await s.load();
  });
  tearDown(() => account.state = null);

  test('only paid Pro may turn the mark off', () async {
    await s.setBool('exportMark', false);
    for (final (state, on) in [
      (null, true),
      (plan(pro: false), true),
      (plan(pro: true, trial: true), true),
      (plan(pro: true), false),
      // Renewed while the phone was offline, perhaps.
      (plan(pro: true, left: const Duration(days: -1)), false),
      // Ended long ago, and the phone never came online.
      (plan(pro: true, left: const Duration(days: -9)), true),
    ]) {
      account.state = state;
      expect(exportMarkOn, on);
      expect(marked(markdownToDocx('# A')), on);
    }
    // It is there until the customer turns it off.
    account.state = plan(pro: true);
    await s.setBool('exportMark', true);
    expect(exportMarkOn, isTrue);
  });

  test('no prompt rates a candidate or writes a patient record', () {
    expect(aiReports, hasLength(31));
    expect(aiReportOf('interview'), isNull);
    expect(aiReportOf('health'), isNull);
    final p = aiPrompt(aiReports.first, 'en', uiLang: 'en', mark: true);
    expect(p, contains('the word "Meet Note"'));
    expect(p, isNot(contains('MeetNote')));
  });

  testWidgets('the setting leads to the plans, or is a switch', (tester) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('page_minutes')));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('export_mark'));
    expect(row, findsOneWidget);
    expect(find.text(t('mark_locked')), findsOneWidget);
    expect(find.textContaining('MeetNote'), findsNothing);
    account.state = plan(pro: true, trial: true);
    account.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(row).onChanged, isNull);
    account.state = plan(pro: true);
    account.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(s.exportMark, isFalse);
    account.state = null;
    account.notifyListeners();
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PlansScreen), findsOneWidget);
  });

  testWidgets('it says where the meeting goes before sending', (tester) async {
    AiApp? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async =>
                got = await pickAiApp(c, const [(id: 'x', name: 'Claude')]),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_send_note')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai_app_Claude')));
    await tester.pumpAndSettle();
    expect(got?.id, 'x');
  });

  testWidgets('no pointing at another AI once there is a report', (
    tester,
  ) async {
    Future<void> show(bool quiet) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AiSendBar(
            report: null,
            sent: false,
            quiet: quiet,
            onPick: () {},
            onSend: () {},
            onChangeApp: () {},
          ),
        ),
      ),
    );
    await show(false);
    expect(find.text(t('ai_guide_pick')), findsOneWidget);
    await tester.pumpAndSettle();
    await show(true);
    expect(find.text(t('ai_guide_pick')), findsNothing);
    expect(find.byKey(const ValueKey('ai_send')), findsOneWidget);
  });

  test('prompts in every language name this edition', () {
    for (final ui in ['vi', 'en', 'ja', 'ko', 'zh', 'de', 'es', 'pt']) {
      for (final r in aiReports) {
        final p = aiPrompt(r, 'ja', uiLang: ui, mark: true);
        expect(p, contains('Meet Note · wtemple.app'), reason: '$ui ${r.id}');
        expect(p, isNot(contains('MeetNote')), reason: '$ui ${r.id}');
        expect(r.outline(ui), isNotEmpty);
      }
    }
  });

  test('an edited prompt keeps the mark on the free plan only', () async {
    final r = aiReports.first;
    await savePrompt(r, 'en', 'My own way of writing it.');
    const line = 'Meet Note · wtemple.app';
    expect(promptFor(r, 'en'), contains(line));
    account.state = plan(pro: true);
    await s.setBool('exportMark', false);
    expect(promptFor(r, 'en'), 'My own way of writing it.');
  });

  test('a report type this edition lacks is asked for again', () async {
    // Kept on the full edition and brought here by a backup.
    await s.set('aiReport', 'interview');
    expect(keptAiReport(), isNull);
  });

  test('the foot of a Word file links to the site with the mark only', () {
    bool link(List<int> docx) => utf8
        .decode(
          ZipDecoder().decodeBytes(docx).findFile('word/footer1.xml')!.content
              as List<int>,
        )
        .contains('Meet Note · ');
    expect(link(markdownToDocx('# A')), isTrue);
    expect(link(markdownToDocx('# A', mark: false)), isFalse);
  });
}
