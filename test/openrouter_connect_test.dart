import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Signing in to OpenRouter when the browser cannot come back to the app:
/// the user cancels, or copies the code by hand.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final kept = <String, String>{};
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final a = call.arguments as Map;
        if (call.method == 'read') return kept[a['key']];
        if (call.method == 'write') kept['${a['key']}'] = '${a['value']}';
        if (call.method == 'delete') kept.remove(a['key']);
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async => true,
    );
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'plan': 'paid',
      'llmProvider': 'openrouter',
    });
    await Settings.instance.load();
    httpClient = MockClient(
      (r) async => http.Response(
        jsonEncode({'key': 'sk-or-${jsonDecode(r.body)['code']}'}),
        200,
      ),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<Finder> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1236, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('page_ai')));
    await settle(tester);
    final connect = find.text(t('openrouter_connect'));
    await tester.ensureVisible(connect.first);
    await tester.tap(connect.first);
    await settle(tester);
    expect(find.text(t('openrouter_waiting')), findsOneWidget);
    return connect;
  }

  testWidgets('a code copied by hand signs in', (tester) async {
    await open(tester);
    await tester.tap(find.text(t('openrouter_manual')));
    await settle(tester);
    expect(find.text(t('openrouter_code')), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'abc',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(Settings.instance.key(ApiKey.openrouter), 'sk-or-abc');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 11));
  });

  testWidgets('after Cancel it can be tried again', (tester) async {
    final connect = await open(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(t('cancel')),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(connect.first);
    await settle(tester);
    expect(find.text(t('openrouter_waiting')), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(t('cancel')),
      ),
    );
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 11));
  });
}
