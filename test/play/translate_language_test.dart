/// Live translation while the app follows the phone's language, as it does
/// from the start in the commercial edition. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/screens/language_packs_screen.dart';
import 'package:meetnote/screens/translate_ui.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine extends TranslateEngine {
  @override
  bool get available => true;
  @override
  Future<Set<String>> models() async => {'en'};
  @override
  Future<void> download(String lang) async {}
  @override
  Future<void> delete(String lang) async {}
  @override
  Future<Map<String, double>> identify(String text) async => {};
  @override
  Future<String> translate(String text, String from, String to) async => text;
  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  // Swedish: a phone language that cannot be translated into.
  for (final (phone, reader) in [('vi', 'vi'), ('ja', 'ja'), ('sv', 'en')]) {
    testWidgets('a phone in $phone reads translations in $reader', (
      tester,
    ) async {
      Settings.phoneLang = phone;
      addTearDown(() => Settings.phoneLang = null);
      final before = TranslateEngine.instance;
      TranslateEngine.instance = _Engine();
      addTearDown(() => TranslateEngine.instance = before);
      SharedPreferences.setMockInitialValues({'liveTranslate': true});
      FlutterSecureStorage.setMockInitialValues({});
      final s = Settings.instance;
      await s.load();
      expect(s.uiLang, 'system');
      expect(s.liveTranslate, isTrue);
      expect(translateReader(s), reader);

      tester.view.physicalSize = const Size(400, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: LanguagePacksScreen()));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('translate_to')),
          matching: find.textContaining(languageOf(reader)!.native),
        ),
        findsOneWidget,
      );
    });
  }
}
