/// "My context" in the commercial edition: what is sent and what is said
/// about it. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/my_context_screen.dart';
import 'package:meetnote/services/my_context.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  if (!isPlayEdition) {
    test('needs MEETNOTE_PLAY', () {}, skip: 'commercial edition only');
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  final s = Settings.instance;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() {
    s.myContext = const MyContext();
    s.glossary = '';
  });

  test('a long context is cut to what the plan can carry, oldest first', () {
    final full = MyContext(
      items: [
        ContextItem(ContextKind.name, 'Anna Weber', at: DateTime(2020)),
        ContextItem(ContextKind.role, 'pm', at: DateTime(2020)),
        for (final k in [ContextKind.partner, ContextKind.term])
          for (var i = 0; i < 30; i++)
            ContextItem(
              k,
              '${k.name} number $i ${'x' * 30}',
              at: DateTime(2026, 1, 1 + i),
            ),
      ],
    );
    s.myContext = full;
    s.glossary = 'PLX = new product';
    expect(full.promptNote().length, greaterThan(2 * 1000));
    final sent = s.contextText;
    expect(
      sent.length,
      lessThanOrEqualTo(Settings.playContextChars + 2 + s.glossary.length),
    );
    expect(sent, contains('Anna Weber'));
    expect(sent, contains('project manager'));
    expect(sent, contains('partner number 29 '));
    expect(sent, isNot(contains('partner number 0 ')));
    expect(sent, endsWith('PLX = new product'));
    // Nothing is lost on the device.
    expect(s.myContext.items, hasLength(62));
  });

  test('the page and the legal texts say it goes through our server', () async {
    SharedPreferences.setMockInitialValues({'uiLang': 'en'});
    await s.load();
    expect(t('ctx_privacy'), contains('through our server'));
    final privacy = File('assets/legal/play/privacy_en.md').readAsStringSync();
    expect('"My context"'.allMatches(privacy).length, greaterThanOrEqualTo(2));
    expect(privacy, contains('nothing is added until you agree'));
  });

  for (final l in languageCodes) {
    testWidgets('the page fits a narrow phone, $l', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'uiLang': l,
        'contextCheckedAt': DateTime.now().toIso8601String(),
      });
      await s.load();
      s.myContext = MyContext(
        items: [
          ContextItem(ContextKind.role, 'interpreter'),
          ContextItem(ContextKind.partner, 'Northwind Trading Company Limited'),
        ],
        since: DateTime.now(),
      );
      await tester.pumpWidget(const MaterialApp(home: MyContextScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(t('ctx_privacy')), findsOneWidget);
    });
  }
}
