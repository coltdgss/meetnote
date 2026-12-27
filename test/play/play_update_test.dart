/// "Check for updates" in the commercial edition asks Google Play, never
/// GitHub, and does not call a copy from elsewhere up to date. Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/play_update.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }
  const channel = MethodChannel('meetnote/play_update');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  void answer(Future<Object?> Function() reply) =>
      messenger.setMockMethodCallHandler(channel, (_) => reply());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Settings.instance.load();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> tapCheck(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('page_about')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('update_check')));
    await tester.pumpAndSettle();
  }

  testWidgets('a newer version offers Google Play', (tester) async {
    answer(() async => 'available');
    await tapCheck(tester);
    expect(find.text(t('play_update_available')), findsOneWidget);
    expect(find.text(t('play_update_open')), findsOneWidget);
    expect(PlayUpdate.page.host, 'play.google.com');
  });

  testWidgets('the latest version says so', (tester) async {
    answer(() async => 'latest');
    await tapCheck(tester);
    expect(find.text(t('update_latest')), findsOneWidget);
    expect(find.text(t('play_update_open')), findsNothing);
  });

  testWidgets('a copy from elsewhere is not called the latest', (tester) async {
    answer(() async => 'elsewhere');
    await tapCheck(tester);
    expect(find.text(t('play_update_elsewhere')), findsOneWidget);
    expect(find.text(t('update_latest')), findsNothing);
  });

  testWidgets('no answer is not called the latest', (tester) async {
    answer(() async => throw PlatformException(code: 'x'));
    await tapCheck(tester);
    expect(find.text(t('play_update_failed')), findsOneWidget);
    expect(find.text(t('update_latest')), findsNothing);
  });
}
