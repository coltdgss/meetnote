/// What the user sees of a meeting that was partly heard on the device.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final s = Settings.instance;
  late Directory dir;

  Future<void> start(Map<String, Object> prefs) async {
    dir = Directory.systemTemp.createTempSync('mn_oui');
    addTearDown(() => dir.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'plan': 'paid',
      ...prefs,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    for (final ch in const [
      'plugins.it_nomads.com/flutter_secure_storage',
      'com.ryanheise.just_audio.methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(ch),
        (_) async => ch.contains('audio') ? <String, dynamic>{} : null,
      );
    }
    await s.load();
  }

  Future<void> open(WidgetTester tester) async {
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    await tester.runAsync(() async {
      await MeetingStore.instance.save(
        Meeting(
          id: 'm',
          title: 'Họp.',
          createdAt: DateTime(2026, 12, 1, 9),
          audioFile: 'audio.wav',
          status: MeetingStatus.done,
          liveStt: 'soniox',
          segments: [
            Segment(speaker: 'A', text: 'Xin chào', start: 0, end: 9),
            Segment(speaker: 'A', text: 'Khi mất mạng', start: 10, end: 19),
          ],
          deviceSpans: [MicGap(start: 10, end: 20, reason: 'on_device')],
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: MeetingScreen(meetingId: 'm')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('the part is listed, with a button; a failure changes nothing', (
    tester,
  ) async {
    await start({});
    await tester.runAsync(() => s.setKey(ApiKey.soniox, 'k'));
    httpClient = MockClient((_) async => http.Response('{}', 500));
    addTearDown(() => httpClient = http.Client());
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('device_spans')));
    await tester.pumpAndSettle();
    expect(find.text('${fmtTime(10)}–${fmtTime(20)}'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('rehear_10')));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SnackBar), findsOneWidget);
    final m = await tester.runAsync(() => MeetingStore.instance.load('m'));
    expect(m!.segments.last.text, 'Khi mất mạng');
    expect(m.deviceSpans, hasLength(1));
    await tester.runAsync(() => s.setKey(ApiKey.soniox, ''));
  });

  testWidgets('without a key there is no button', (tester) async {
    await start({});
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('device_spans')));
    await tester.pumpAndSettle();
    expect(find.text('${fmtTime(10)}–${fmtTime(20)}'), findsOneWidget);
    expect(find.byKey(const ValueKey('rehear_10')), findsNothing);
  });

  for (final live in ['soniox', 'local']) {
    testWidgets('the switch, live with $live', (tester) async {
      await start({'liveStt': live, 'liveLocalDefault': true});
      tester.view.physicalSize = const Size(400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('page_recording')));
      await tester.pumpAndSettle();
      final advanced = find.text(t('advanced'));
      if (advanced.evaluate().isNotEmpty) {
        await tester.tap(advanced.first);
        await tester.pumpAndSettle();
      }
      final it = find.byKey(const ValueKey('offline_local'));
      if (live == 'local') {
        expect(it, findsNothing);
        return;
      }
      expect(s.offlineLocal, isTrue);
      await tester.tap(it);
      await tester.pumpAndSettle();
      expect(s.offlineLocal, isFalse);
    });
  }
}
