import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/guide_pulse.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/recording_host.dart';
import 'package:meetnote/screens/spotlight.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The guided way to an AI app on a meeting: choose the kind of report,
/// its prompt is copied, then the send button is pointed at.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  String? copied;
  final opened = <String>[];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('mn_ai');
    copied = null;
    opened.clear();
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch') opened.add('${call.arguments}');
        return true;
      },
    );
    for (final ch in const [
      'plugins.it_nomads.com/flutter_secure_storage',
      'com.ryanheise.just_audio.methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(ch),
        (call) async => ch.contains('audio') ? <String, dynamic>{} : null,
      );
    }
    await Settings.instance.load();
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    await MeetingStore.instance.save(
      Meeting(
        id: 'm',
        title: 'Họp.',
        createdAt: DateTime(2026, 12, 1, 9),
        audioFile: 'audio.ogg',
        status: MeetingStatus.done,
        segments: [Segment(speaker: 'A', text: 'Xin chào', start: 0, end: 2)],
      ),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester, {bool settle = true}) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: MeetingScreen(meetingId: 'm')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    if (settle) await tester.pumpAndSettle();
  }

  bool glows(WidgetTester tester, String key) => tester
      .widget<GuidePulse>(
        find.ancestor(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(GuidePulse),
        ),
      )
      .active;

  testWidgets('choose, copied, send', (tester) async {
    await open(tester);
    expect(glows(tester, 'ai_pick'), isTrue);
    expect(glows(tester, 'ai_send'), isFalse);
    // Sending first asks for the kind too.
    await tester.tap(find.byKey(const ValueKey('ai_send')));
    await tester.pumpAndSettle();
    expect(find.text(t('ai_pick_title')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai_minutes')));
    await tester.pumpAndSettle();
    expect(copied, startsWith('Bạn là thư ký cuộc họp.'));
    expect(copied, isNot(contains('Xin chào')));
    expect(glows(tester, 'ai_pick'), isFalse);
    expect(glows(tester, 'ai_send'), isTrue);
    expect(find.text(t('ai_r_minutes')), findsOneWidget);
    expect(Settings.instance.aiRecent, 'minutes');

    // On a computer: prompt and transcript together, and the page opens.
    await tester.tap(find.byKey(const ValueKey('ai_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude'));
    await tester.pump();
    expect(copied, contains('議事録'));
    expect(copied, contains('Xin chào'));
    await tester.pumpAndSettle();
    expect(opened.single, contains('claude.ai'));
    expect(glows(tester, 'ai_send'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the glow stops beating by itself', (tester) async {
    await open(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(tester.hasRunningAnimations, isFalse);
    expect(glows(tester, 'ai_pick'), isTrue);
  });

  testWidgets('the list fits a small phone, by trade and with the prompt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('ai_pick')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('ai_g_business')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_g_business')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_exec')), findsNothing);
    await tester.tap(find.byTooltip(t('ai_see')).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('商談報告書'), findsWidgets);
    await tester.tap(find.text(t('ai_use')));
    await tester.pumpAndSettle();
    expect(copied, contains('商談報告書'));
    expect(tester.takeException(), isNull);
  });

  group('spotlight', () {
    setUp(() {
      Spotlight.enabled = true;
      Spotlight.reset();
    });
    tearDown(() => Spotlight.enabled = false);

    testWidgets('leads through both steps, once', (tester) async {
      await open(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t('spot_ai_pick')), findsOneWidget);
      // A tap on the lit button does what the button does.
      await tester.tap(
        find.byKey(const ValueKey('ai_pick')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.text(t('spot_ai_pick')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ai_exec')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t('spot_ai_send')), findsOneWidget);
      // A tap elsewhere only closes it.
      await tester.tapAt(const Offset(20, 200));
      await tester.pumpAndSettle();
      expect(find.text(t('spot_ai_send')), findsNothing);
      expect(find.text(t('chat_app_pick')), findsNothing);
      expect(Settings.instance.hintsSeen, {'ai_pick', 'ai_send'});

      await tester.pumpWidget(const SizedBox());
      await open(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t('spot_ai_pick')), findsNothing);
    });

    testWidgets('goes away by itself', (tester) async {
      await open(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t('spot_close')), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text(t('spot_close')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays away while a meeting is recorded', (tester) async {
      RecordingHost.instance.start(null);
      addTearDown(() => RecordingHost.instance.end(null));
      await open(tester, settle: false);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(t('spot_close')), findsNothing);
      expect(Settings.instance.hintsSeen, isEmpty);
    });
  });
}
