import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    await Settings.instance.load();
  });

  test('the quick switch goes back and forth between the two languages', () {
    final s = Settings.instance;
    expect([s.quickLangA, s.quickLangB], ['vi', 'ja']);
    expect(s.quickNext('vi'), 'ja');
    expect(s.quickNext('ja'), 'vi');
    // From any other language (e.g. auto) it goes to the first one.
    expect(s.quickNext('auto'), 'vi');
  });

  testWidgets('one tap switches the language shown', (tester) async {
    var lang = 'vi';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => QuickLangSwitch(
                current: lang,
                onChanged: (v) => setState(() => lang = v),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('VI'), findsOneWidget);
    expect(find.text('JA'), findsOneWidget);
    await tester.tap(find.byType(QuickLangSwitch));
    await tester.pump();
    expect(lang, 'ja');
    await tester.tap(find.byType(QuickLangSwitch));
    await tester.pump();
    expect(lang, 'vi');
  });
}
