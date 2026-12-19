import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/memo_screen.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The record fits a narrow phone, its line chips open the transcript,
  // and an item can be edited in place.
  testWidgets('meeting record on a narrow screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    await Settings.instance.load();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final m = Meeting(
      id: 'x',
      title: 'T',
      createdAt: DateTime(2026, 12, 18),
      audioFile: 'a.m4a',
      segments: [Segment(speaker: 'A', text: 'hi', start: 0, end: 1)],
      analysis: {
        'memo': {
          'lang': 'vi',
          'title': 'Kế hoạch website (họp 18/12)',
          'info': {'date': '2026-12-18 10:00', 'attendees': 'Lan, Minh'},
          'conclusion': 'Làm trang chủ trước.',
          'decisions': [
            {'text': 'Làm trang chủ trước', 'by': 'Lan', 'seg': 1},
          ],
          'changes': [],
          'parties': [
            {'group': 'Nội bộ', 'name': 'Nhóm thiết kế', 'role': 'Vẽ màn hình'},
          ],
          'abilities': [],
          'rules': [],
          'risks': [
            {'kind': 'question', 'text': 'Đủ ngân sách không?', 'seg': 1},
          ],
          'todo': [
            {
              'priority': 'high',
              'task': 'Gửi báo giá cho khách hàng trước thứ Sáu tuần này',
              'owner': 'Minh',
              'due': '20/12',
              'seg': 1,
            },
          ],
          'next_meeting': '25/12 10:00',
        },
      },
    );
    final opened = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MemoScreen(meeting: m, openLine: (seg) async => opened.add(seg)),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Kế hoạch website (họp 18/12)'), findsOneWidget);
    expect(find.text('1. Quyết định'), findsOneWidget);

    await tester.tap(find.text('#1').first);
    expect(opened, [1]);

    // Edit the decision.
    await tester.tap(find.text('Làm trang chủ trước'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'Làm trang chủ và blog',
    );
    await tester.tap(find.byType(FilledButton).last);
    await tester.pump();
    expect(
      ((m.analysis!['memo'] as Map)['decisions'] as List).single['text'],
      'Làm trang chủ và blog',
    );
  });
}
