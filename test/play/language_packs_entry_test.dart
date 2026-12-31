/// The language packs open from the Language page too. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/language_packs_screen.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  for (final page in ['language', 'recording']) {
    testWidgets('the $page page leads to the packs', (tester) async {
      SharedPreferences.setMockInitialValues({'liveStt': 'local'});
      FlutterSecureStorage.setMockInitialValues({});
      await Settings.instance.load();
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('page_$page')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t('lang_packs')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(LanguagePacksScreen), findsOneWidget);
    });
  }
}
