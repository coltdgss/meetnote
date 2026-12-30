import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/memo_screen.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A meeting record without a conclusion is still sent as a Word file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a record without a conclusion is shared', (tester) async {
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    final dir = Directory.systemTemp.createTempSync('memo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final shared = <Map>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared.add(call.arguments as Map);
        return 'ok';
      },
    );
    await Settings.instance.load();
    final m = Meeting(
      id: 'x',
      title: 'T',
      createdAt: DateTime(2026, 12, 18),
      audioFile: 'a.m4a',
      analysis: {
        'memo': {
          'lang': 'vi',
          'title': 'Họp nhanh',
          'decisions': [
            {'text': 'Làm trang chủ trước'},
          ],
        },
      },
    );
    await tester.pumpWidget(MaterialApp(home: MemoScreen(meeting: m)));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.description_outlined).first);
    for (var i = 0; i < 10 || (shared.isEmpty && i < 500); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(shared, hasLength(1));
    expect('${shared.single['paths']}', contains('Họp nhanh.docx'));
    expect(shared.single['text'], isNull);
  });
}
