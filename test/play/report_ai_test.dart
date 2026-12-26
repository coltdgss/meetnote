/// Reporting AI content from inside the commercial edition, as Google
/// Play's AI-generated content policy asks. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/report_ai.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  final sent = <Map<String, dynamic>>[];
  var status = 200;
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (c) async => c.method == 'read' ? 'key-1' : null,
        );
    sent.clear();
    status = 200;
    Account.instance.reset();
    httpClient = MockClient((r) async {
      expect(r.url.path, '/v1/reports');
      if (status == 200) sent.add(jsonDecode(r.body) as Map<String, dynamic>);
      return http.Response(
        jsonEncode(status == 200 ? {'id': 'ab12cd34ef'} : {'error': 'x'}),
        status,
      );
    });
  });

  Future<void> open(
    WidgetTester tester, {
    String lang = 'en',
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({'uiLang': lang});
    await tester.runAsync(Settings.instance.load);
    // A narrow phone, 320 dp.
    tester.view.physicalSize = const Size(960, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: ReportAiButton(place: 'answer', text: () => 'A rude answer'),
        ),
      ),
    );
    await tester.tap(find.text(t('air_button')));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.text(t(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('sends the reason and note, and no AI text unless chosen', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'air_send');
    expect(sent, isEmpty, reason: 'needs a reason first');
    await tap(tester, 'air_offensive');
    await tester.enterText(find.byType(TextField).first, 'It insults Dana');
    await tap(tester, 'air_send');
    expect(sent, [
      {
        'reason': 'offensive',
        'place': 'answer',
        'note': 'It insults Dana',
        'text': '',
      },
    ]);
    expect(find.textContaining('ab12cd34ef'), findsOneWidget);
  });

  testWidgets('the AI text can be cut down before it is sent', (tester) async {
    await open(tester);
    await tap(tester, 'air_wrong');
    await tap(tester, 'air_with_text');
    final box = find.byKey(const ValueKey('air_text'));
    expect(tester.widget<TextField>(box).controller!.text, 'A rude answer');
    await tester.enterText(box, 'rude');
    await tap(tester, 'air_send');
    expect(sent.single['text'], 'rude');
  });

  testWidgets('says when it was not sent, and can try again', (tester) async {
    await open(tester);
    await tap(tester, 'air_other');
    status = 500;
    await tap(tester, 'air_send');
    expect(find.text(t('air_failed')), findsOneWidget);
    status = 200;
    await tap(tester, 'air_send');
    expect(sent, hasLength(1));
    expect(find.text(t('air_failed')), findsNothing);
  });

  testWidgets('fits a narrow phone with large text in every language', (
    tester,
  ) async {
    for (final lang in languageCodes) {
      await open(tester, lang: lang, scale: 1.3);
      await tap(tester, 'air_with_text');
      expect(tester.takeException(), isNull, reason: lang);
      for (final chip in find.byType(ChoiceChip).evaluate()) {
        expect(chip.size!.height, greaterThanOrEqualTo(44), reason: lang);
      }
    }
  });

  test('takes the text out of a report, without keys and times', () {
    expect(
      plainAiText({
        'title': 'Price',
        'again': [
          {'seg': 2, 'time': '01:15', 'text': ' Which one? '},
        ],
      }),
      'Price\nWhich one?',
    );
  });
}
