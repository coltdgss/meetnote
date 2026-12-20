import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/search.dart';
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
      // The menu is short: a status card and one row per topic, with the
      // current choice under each title.
      expect(find.byKey(const ValueKey('settings_status')), findsOneWidget);
      if (plan == 'free') {
        expect(find.textContaining(t('plan_free_short')), findsOneWidget);
      }
      expect(find.text(t('mic_mode')), findsNothing);
      // Every page opens; "Advanced" starts closed and opens on tap.
      for (final page in const [
        'ai',
        'language',
        'recording',
        'minutes',
        'people',
        'about',
      ]) {
        final row = find.byKey(ValueKey('page_$page'));
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        final adv = find.byKey(const ValueKey('advanced'));
        if (adv.evaluate().isNotEmpty) {
          await tester.ensureVisible(adv);
          await tester.pumpAndSettle();
          await tester.tap(adv);
          await tester.pumpAndSettle();
        }
        final list = find.byType(ListView).last;
        for (var i = 0; i < 20; i++) {
          await tester.drag(list, const Offset(0, -300));
          await tester.pump();
        }
        expect(tester.takeException(), isNull, reason: page);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      // Recording: the main choice is on the page, the rest under Advanced.
      await tester.tap(find.byKey(const ValueKey('page_recording')));
      await tester.pumpAndSettle();
      expect(find.text(t('mic_mode')), findsOneWidget);
      expect(find.text(t('live_stt')), findsOneWidget);
      expect(find.text(t('audio_quality')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      // Search finds a setting without accents and opens its page with
      // Advanced open.
      await tester.tap(find.byKey(const ValueKey('settings_search')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        foldText(t('audio_quality')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, t('audio_quality')));
      await tester.pumpAndSettle();
      // The page may open with the setting below the fold (the mic mode
      // help above it is long), so scroll to it.
      await tester.scrollUntilVisible(
        find.text(t('audio_quality')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(t('audio_quality')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
