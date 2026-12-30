/// Asking for a missing display language and reporting a wrong translation.
/// Run with: flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/screens/ui_language_request.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/ui_languages.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  final sent = <(String, Map<String, dynamic>)>[];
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
      if (status == 200) {
        sent.add((r.url.path, jsonDecode(r.body) as Map<String, dynamic>));
      }
      return http.Response(
        jsonEncode(status == 200 ? {'id': 'ab12cd34ef'} : {'error': 'x'}),
        status,
      );
    });
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    String lang = 'en',
    String phone = 'en',
    double scale = 1,
    bool fresh = true,
  }) async {
    if (fresh) SharedPreferences.setMockInitialValues({'uiLang': lang});
    await tester.runAsync(Settings.instance.load);
    tester.platformDispatcher.localeTestValue = Locale(phone);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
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
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('sends the picked language and nothing else', (tester) async {
    await show(tester, const UiLanguageLinks());
    await tap(tester, find.byKey(const ValueKey('ulr_button')));
    final send = find.widgetWithText(FilledButton, t('ulr_send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    // Offered languages are the missing ones only.
    expect(find.byKey(const ValueKey('ulr_fr')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('ulr_search')), 'thai');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('ulr_th')));
    status = 503;
    await tap(tester, send);
    expect(find.text(t('air_failed')), findsOneWidget);
    expect(sent, isEmpty);
    status = 200;
    await tap(tester, send);
    expect(sent.single.$1, '/v1/languages');
    expect(sent.single.$2, {'lang': 'th'});
    expect(
      find.text(t('ulr_thanks').replaceAll('{x}', requestableLanguages['th']!)),
      findsOneWidget,
    );
  });

  testWidgets('a wrong translation goes with its language', (tester) async {
    await show(tester, const UiLanguageLinks(), lang: 'sv');
    await tap(tester, find.byKey(const ValueKey('trw_button')));
    await tester.enterText(find.byKey(const ValueKey('trw_text')), 'Fel');
    await tester.enterText(find.byKey(const ValueKey('trw_better')), 'Rätt');
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(FilledButton, t('air_send')));
    expect(sent.single.$1, '/v1/reports');
    expect(sent.single.$2, {
      'reason': 'translation',
      'place': 'sv',
      'text': 'Fel',
      'note': 'Rätt',
    });
  });

  testWidgets('asks once about the language of the phone', (tester) async {
    const card = ValueKey('ulr_card');
    await show(
      tester,
      const MissingLanguageCard(),
      lang: 'system',
      phone: 'fr',
    );
    expect(find.byKey(card), findsNothing);
    await show(
      tester,
      const MissingLanguageCard(),
      lang: 'system',
      phone: 'th',
    );
    expect(find.byKey(card), findsOneWidget);
    await tap(tester, find.text(t('ulr_ask_no')));
    expect(find.byKey(card), findsNothing);
    await show(
      tester,
      const MissingLanguageCard(),
      lang: 'system',
      phone: 'th',
      fresh: false,
    );
    expect(find.byKey(card), findsNothing);
    expect(sent, isEmpty);
  });

  test('Simplified Chinese counts as missing, Traditional does not', () {
    expect(missingLanguage(const Locale('zh', 'CN')), 'zh-Hans');
    expect(missingLanguage(const Locale('zh', 'TW')), isNull);
    for (final c in languageCodes) {
      if (c != 'zh') expect(missingLanguage(Locale(c)), isNull, reason: c);
    }
  });

  testWidgets('fits a narrow phone with large text in every language', (
    tester,
  ) async {
    // The card only shows while the app falls back to another language.
    await show(
      tester,
      const MissingLanguageCard(),
      lang: 'system',
      phone: 'th',
      scale: 1.3,
    );
    expect(find.byKey(const ValueKey('ulr_card')), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final lang in languageCodes) {
      await show(
        tester,
        const UiLanguageLinks(),
        lang: lang,
        phone: 'th',
        scale: 1.3,
      );
      expect(tester.takeException(), isNull, reason: lang);
      for (final b in ['ulr_button', 'trw_button']) {
        final f = find.byKey(ValueKey(b));
        expect(tester.getSize(f).height, greaterThanOrEqualTo(44));
        await tap(tester, f);
        expect(tester.takeException(), isNull, reason: '$lang $b');
        expect(find.byType(BottomSheet), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
      }
    }
  });
}
