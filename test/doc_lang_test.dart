import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/memo_screen.dart';
import 'package:meetnote/services/brief.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/memo.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Meeting _meeting({String? outputLang, Map<String, dynamic>? analysis}) =>
    Meeting(
      id: 'x',
      title: 'T',
      createdAt: DateTime(2026, 12, 20),
      audioFile: 'a.m4a',
      outputLang: outputLang,
      segments: [Segment(speaker: 'A', text: 'hi', start: 0, end: 1)],
      analysis:
          analysis ??
          {
            'summary': 'S',
            'decisions': [
              {'text': 'D'},
            ],
            'action_items': [
              {'task': 'X', 'owner': 'Lan'},
            ],
          },
    );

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
    await Settings.instance.set('uiLang', 'vi');
  });

  test('report headings follow the report language, not the app', () {
    // App in Vietnamese, report written in Japanese for a partner.
    final ja = meetingMarkdown(_meeting(outputLang: 'ja'));
    expect(ja, contains('## 要約'));
    expect(ja, isNot(contains('## Tóm tắt')));
    // English report.
    final en = meetingMarkdown(_meeting(outputLang: 'en'));
    expect(en, contains('## Summary'));
    // The language saved with the analysis wins over a later change.
    final saved = meetingMarkdown(
      _meeting(
        outputLang: 'en',
        analysis: {'summary': 'S', 'report_lang': 'ja'},
      ),
    );
    expect(saved, contains('## 要約'));
    // The app itself stays in Vietnamese afterwards.
    expect(t('summary'), 'Tóm tắt');
  });

  test('bilingual report has both headings', () {
    expect(
      meetingMarkdown(_meeting(outputLang: 'both')),
      contains('Tóm tắt / 要約'),
    );
  });

  test('brief follows the report language', () {
    final b = meetingBrief(_meeting(outputLang: 'ja'));
    expect(b, isNot(contains(t('brief_conclusion'))));
  });

  test('memo has headings in every app language', () {
    for (final l in languageCodes) {
      final labels = memoLabels(l);
      expect(labels.length, memoLabels('en').length, reason: l);
      expect(labels['todo_cols']!.split('|').length, 5, reason: l);
    }
    expect(memoLabels('ko')['conclusion'], '결론');
    // Unresolved "same as meeting" uses the app language.
    expect(memoLabels('meeting')['conclusion'], 'Kết luận');
  });

  testWidgets('record language is chosen before making it', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final m = _meeting(outputLang: 'ja', analysis: {'summary': 'S'});
    await tester.pumpWidget(MaterialApp(home: MemoScreen(meeting: m)));
    await tester.pumpAndSettle();
    expect(find.text(t('memo_lang')), findsOneWidget);
    expect(find.text('日本語'), findsOneWidget);
    await tester.tap(find.text('日本語'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-en')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('board-done')));
    await tester.pumpAndSettle();
    expect(find.text('Song ngữ: 日本語 + English'), findsOneWidget);
  });
}
