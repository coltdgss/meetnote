import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/desktop_frame.dart';
import 'package:meetnote/screens/home_screen.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/screens/projects_ui.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/screens/recording_host.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The computer window (tests run on Linux, which counts as a computer).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('mn_desk');
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'updateCheckedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    for (final ch in const [
      'plugins.it_nomads.com/flutter_secure_storage',
      'com.ryanheise.just_audio.methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(ch),
        (call) async => call.method.startsWith('is')
            ? true
            : ch.contains('audio')
            ? <String, dynamic>{}
            : null,
      );
    }
    await Settings.instance.load();
    MeetingStore.instance.useRoot(Directory('${dir.path}/meetings'));
    ProjectStore.instance.dirOverride = dir;
    await ProjectStore.instance.load(force: true);
    for (var i = 1; i <= 12; i++) {
      await MeetingStore.instance.save(
        Meeting(
          id: 'd$i',
          title: 'Cuộc họp $i.',
          createdAt: DateTime(2026, 12, i, 9),
          audioFile: 'audio.ogg',
          status: MeetingStatus.recorded,
          segments: [Segment(speaker: 'A', text: 'Xin chào', start: 0, end: 2)],
        ),
      );
    }
  });

  tearDown(() => dir.deleteSync(recursive: true));

  void window(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: page));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('the record button never covers a meeting', (tester) async {
    for (final size in const [Size(1264, 660), Size(700, 600)]) {
      window(tester, size);
      await open(tester, HomeScreen(key: ValueKey(size)));
      final bar = tester.getRect(find.text(t('record')));
      final list = tester.getRect(find.byType(ListView).last);
      expect(bar.top, greaterThanOrEqualTo(list.bottom), reason: '$size');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('wide windows show the projects beside the list', (tester) async {
    window(tester, const Size(1264, 660));
    await tester.runAsync(() => ProjectStore.instance.create('Dự án A'));
    await open(tester, const HomeScreen());
    expect(find.byType(ProjectDrawer), findsOneWidget);
    await tester.tap(find.text('Dự án A'));
    await tester.pumpAndSettle();
    // Choosing one keeps both the page and the projects in place.
    expect(find.byType(ProjectDrawer), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    ProjectStore.instance.select(null);
    await tester.pumpAndSettle();
  });

  testWidgets('right click and the ⋮ button open a meeting menu', (
    tester,
  ) async {
    window(tester, const Size(1264, 660));
    await open(tester, const HomeScreen());
    await tester.tap(find.text('Cuộc họp 12.'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text(t('move_to_project')), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('more_d12')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t('pick_many')));
    await tester.pumpAndSettle();
    expect(find.text(t('picked_n').replaceAll('{n}', '1')), findsOneWidget);
    // Escape leaves choosing.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(t('record')), findsOneWidget);
  });

  testWidgets('many silent parts never hide the report', (tester) async {
    window(tester, const Size(1264, 660));
    await tester.runAsync(
      () => MeetingStore.instance.save(
        Meeting(
          id: 'gaps',
          title: 'Zoom',
          createdAt: DateTime(2026, 12, 22),
          audioFile: 'audio.wav',
          status: MeetingStatus.done,
          soundSource: 'mic',
          micGaps: [
            for (var i = 0; i < 150; i++)
              MicGap(start: i * 18, end: i * 18 + 10, reason: 'no_signal'),
          ],
          segments: [Segment(speaker: 'A', text: 'Xin chào', start: 0, end: 2)],
        ),
      ),
    );
    await open(tester, const MeetingScreen(meetingId: 'gaps'));
    double tabs() => tester.getSize(find.byType(TabBarView)).height;
    expect(tabs(), greaterThan(350));
    await tester.tap(find.byKey(const ValueKey('mic_gaps')));
    await tester.pumpAndSettle();
    expect(find.byType(ActionChip), findsWidgets);
    expect(tabs(), greaterThan(250));
    expect(tester.takeException(), isNull);
  });

  testWidgets('small phone, keyboard open: the bars above the report fit', (
    tester,
  ) async {
    window(tester, const Size(320, 640));
    await tester.runAsync(
      () => MeetingStore.instance.save(
        Meeting(
          id: 'bars',
          title: 'Zoom',
          createdAt: DateTime(2026, 12, 22),
          audioFile: 'audio.wav',
          status: MeetingStatus.done,
          soundSource: 'mic',
          toConfirm: true,
          analysisStale: true,
          analysis: {'title': 'Zoom', 'summary': 'S'},
          micGaps: [MicGap(start: 5, end: 300, reason: 'call')],
          segments: [Segment(speaker: 'A', text: 'Xin chào', start: 0, end: 9)],
        ),
      ),
    );
    await open(tester, const MeetingScreen(meetingId: 'bars'));
    expect(find.byKey(const ValueKey('confirm_banner')), findsOneWidget);
    expect(find.text(t('stale_report')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Correcting a line opens the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The rest of the bars is one scroll away, and the report keeps room.
    expect(tester.getSize(find.byType(TabBarView)).height, greaterThan(40));
  });

  testWidgets('another language heard: one tap adds it and asks to run', (
    tester,
  ) async {
    window(tester, const Size(360, 720));
    const ja = 'malas gay ta xi mas ê tô mát nê tô ni hông ni ta tô kiêu đô';
    await tester.runAsync(
      () => MeetingStore.instance.save(
        Meeting(
          id: 'other',
          title: 'Zoom',
          createdAt: DateTime(2026, 12, 22),
          audioFile: 'audio.wav',
          status: MeetingStatus.done,
          meetingLang: 'vi',
          segments: [
            for (final at in [370.0, 500.0])
              Segment(speaker: 'A', text: ja, start: at, end: at + 9),
          ],
        ),
      ),
    );
    await open(tester, const MeetingScreen(meetingId: 'other'));
    expect(
      find.text(
        t('other_lang_banner').replaceAll('{n}', '4').replaceAll('{t}', '6:00'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('other-lang-ja')));
    // Saving takes real time, a step at a time.
    for (var i = 0; i < 50; i++) {
      if (find.text(t('choose_mode')).evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text(t('choose_mode')), findsOneWidget);
    expect(tester.takeException(), isNull);
    final m = await tester.runAsync(() => MeetingStore.instance.load('other'));
    expect(m!.meetingLang, 'vi+ja');
  });

  testWidgets('every meeting menu fits a low window', (tester) async {
    window(tester, const Size(1264, 620));
    await open(tester, const MeetingScreen(meetingId: 'd1'));
    for (final (button, last) in [
      (find.text(t('menu_send')), t('chat_app')),
      (find.text(t('menu_redo')), t('feedback')),
      (find.byIcon(Icons.more_vert), t('delete')),
    ]) {
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text(last)).bottom, lessThan(620));
      await tester.tapAt(const Offset(5, 400));
      await tester.pumpAndSettle();
    }
  });

  group('window frame', () {
    final nav = GlobalKey<NavigatorState>();
    Widget app() => MaterialApp(
      navigatorKey: nav,
      builder: (_, child) => DesktopFrame(
        navigatorKey: nav,
        child: RecordingFrame(child: child!),
      ),
      home: const Scaffold(body: Text('HOME')),
    );

    testWidgets('the mouse back button and Alt+Left go back', (tester) async {
      await tester.pumpWidget(app());
      Future<void> page() async {
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) =>
                const Scaffold(body: Focus(autofocus: true, child: Text('P'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('P'), findsOneWidget);
      }

      await page();
      final mouse = await tester.startGesture(
        const Offset(300, 300),
        kind: PointerDeviceKind.mouse,
        buttons: kBackMouseButton,
      );
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('P'), findsNothing);

      await page();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('P'), findsNothing);
    });

    testWidgets('closing the window while recording asks, then saves', (
      tester,
    ) async {
      final host = RecordingHost.instance;
      RecordingFrame.screenForTest = (_) => const Scaffold(body: Text('REC'));
      addTearDown(() {
        RecordingFrame.screenForTest = null;
        RecordScreen.activeId = null;
        host
          ..onStop = null
          ..closing = false
          ..end(null);
      });
      await tester.pumpWidget(app());
      expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);

      var stopped = false;
      host
        ..start(null)
        ..onStop = () {
          stopped = true;
          RecordScreen.activeId = null;
          host.end('m');
        };
      RecordScreen.activeId = 'm';
      await tester.pumpAndSettle();

      final no = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text(t('cancel')));
      await tester.pumpAndSettle();
      expect(await no, AppExitResponse.cancel);
      expect(stopped, isFalse);

      final yes = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      await tester.tap(find.text(t('exit_stop_save')));
      await tester.pumpAndSettle();
      expect(await yes, AppExitResponse.exit);
      expect(stopped, isTrue);
      expect(host.closing, isTrue);
    });
  });
}
