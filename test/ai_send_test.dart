import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/guide_pulse.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/recording_host.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/screens/spotlight.dart';
import 'package:meetnote/services/ai_prompts.dart';
import 'package:meetnote/services/my_prompts.dart';
import 'package:meetnote/services/sync.dart';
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

  testWidgets('kept answers send at once, and can be changed', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('ai_pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_keep')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai_minutes')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_keep')));
    await tester.pump();
    await tester.tap(find.text('Claude'));
    await tester.pumpAndSettle();
    expect(opened.length, 1);

    // Another visit: one tap, no question.
    await tester.pumpWidget(const SizedBox());
    copied = null;
    await open(tester);
    expect(find.text(t('ai_r_minutes')), findsOneWidget);
    expect(glows(tester, 'ai_send'), isFalse);
    await tester.tap(find.byKey(const ValueKey('ai_send')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(opened.length, 2);
    expect(opened.last, contains('claude.ai'));
    expect(copied, allOf(contains('議事録'), contains('Xin chào')));

    // Another app from now on; without the tick it asks again.
    await tester.tap(find.byKey(const ValueKey('ai_change_app')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gemini'));
    await tester.pumpAndSettle();
    expect(Settings.instance.aiApp, startsWith('Gemini|'));
    await tester.tap(find.byKey(const ValueKey('ai_pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_keep')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai_again_minutes')));
    await tester.pumpAndSettle();
    expect(Settings.instance.aiReport, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings show and clear what is kept', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await Settings.instance.set('aiReport', 'minutes');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => openSettingsPage(c, 'minutes'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('kept_aiReport'));
    Finder inTile(String text) =>
        find.descendant(of: tile, matching: find.text(text));
    expect(inTile(t('ai_r_minutes')), findsOneWidget);
    await tester.tap(
      find.descendant(of: tile, matching: find.byTooltip(t('ai_ask'))),
    );
    await tester.pumpAndSettle();
    expect(inTile(t('ai_ask')), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_exec')));
    await tester.pumpAndSettle();
    expect(Settings.instance.aiReport, 'exec');
    expect(inTile(t('ai_r_exec')), findsOneWidget);

    // The list to edit prompts opens them without choosing.
    await tester.tap(find.byKey(const ValueKey('ai_prompts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_minutes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_lock')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai_use')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a kept app that is gone asks again', (tester) async {
    await Settings.instance.set('aiReport', 'minutes');
    await Settings.instance.set('aiApp', 'Old|https://gone.example');
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('ai_send')));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text(t('chat_app_pick')), findsOneWidget);
  });

  testWidgets('a prompt is locked, edited, saved and restored', (tester) async {
    final minutes = aiReportOf('minutes')!;
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('ai_pick')));
    await tester.pumpAndSettle();
    final edit = find.descendant(
      of: find.byKey(const ValueKey('ai_minutes')),
      matching: find.byTooltip(t('ai_see')),
    );
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final box = find.byKey(const ValueKey('ai_prompt_text'));
    TextField field() => tester.widget<TextField>(box);
    expect(field().readOnly, isTrue);
    await tester.tap(find.byKey(const ValueKey('ai_lock')));
    await tester.pumpAndSettle();
    expect(field().readOnly, isFalse);
    final text = field().controller!.text;
    await tester.enterText(box, '$text\nThêm mục nhân sự.');
    await tester.pumpAndSettle();

    // Leaving with unsaved text asks first.
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text(t('ai_drop_q')), findsOneWidget);
    await tester.tap(find.text(t('cancel')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_save')));
    await tester.pumpAndSettle();
    expect(field().readOnly, isTrue);
    expect(find.byKey(const ValueKey('ai_save')), findsNothing);

    // The copied prompt is the edited one.
    await tester.tap(find.byKey(const ValueKey('ai_use')));
    await tester.pumpAndSettle();
    expect(copied, contains('Thêm mục nhân sự.'));
    expect(copied, contains('Ngôn ngữ báo cáo: '));
    expect(promptFor(minutes, 'ja'), contains('Ngôn ngữ báo cáo: 日本語.'));

    await tester.tap(find.byKey(const ValueKey('ai_pick')));
    await tester.pumpAndSettle();
    expect(find.textContaining(t('ai_edited')), findsWidgets);
    await tester.scrollUntilVisible(
      edit,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai_original')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('ai_original')).last);
    await tester.pumpAndSettle();
    expect(Settings.instance.aiPrompts, isEmpty);
    expect(field().controller!.text, text);
    expect(tester.takeException(), isNull);
  });

  test('edited prompts follow the language and the mark, and sync', () async {
    final s = Settings.instance;
    final r = aiReportOf('exec')!;
    final shown = promptFor(r, 'vi');
    expect(shown, contains('Watermark'));
    await savePrompt(r, 'vi', '$shown\nNgắn thôi.');
    expect(promptFor(r, 'vi'), '$shown\nNgắn thôi.');
    await s.setBool('exportMark', false);
    expect(promptFor(r, 'vi'), isNot(contains('Watermark')));
    await s.setBool('exportMark', true);
    await savePrompt(r, 'vi', 'Chỉ viết một câu.');
    expect(promptFor(r, 'vi'), contains('Watermark'));
    expect(promptFor(r, 'vi'), startsWith('Chỉ viết một câu.'));

    // Another device; one with an older app; one that restored the text.
    final here = learnedFromSettings(s);
    final old = {...here}..remove('aiPrompts');
    expect(mergeLearned(old, here, base: here)['aiPrompts'], s.aiPrompts);
    expect(
      mergeLearned(here, {
        ...here,
        'aiPrompts': <String, String>{},
      }, base: here)['aiPrompts'],
      isEmpty,
    );
    await s.setAiPrompts({});
    await applyLearned(s, old);
    expect(s.aiPrompts, isEmpty);
    await applyLearned(s, here);
    expect(s.aiPrompts, hasLength(1));
    await s.load();
    expect(s.aiPrompts, hasLength(1));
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
