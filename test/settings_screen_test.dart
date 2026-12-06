import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A narrow phone (like the emulator in CI) must not overflow.
  for (final plan in const ['free', 'paid']) {
    testWidgets('settings fit a narrow screen ($plan)', (tester) async {
      SharedPreferences.setMockInitialValues({
        'meetingType': 'negotiation',
        'plan': plan,
        'monthlyBudget': 10.0,
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      // Encrypted key storage and the foreground service plugin are not
      // available in unit tests.
      for (final ch in const [
        'plugins.it_nomads.com/flutter_secure_storage',
        'flutter_foreground_task/methods',
      ]) {
        messenger.setMockMethodCallHandler(
          MethodChannel(ch),
          (call) async => call.method.startsWith('is') ? true : null,
        );
      }
      await Settings.instance.load();
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pump();
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 30; i++) {
        await tester.drag(list, const Offset(0, -300));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
