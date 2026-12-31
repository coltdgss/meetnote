import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/lang_board.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/keep_alive.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A meeting that began in one language can go on in two (or any others)
/// without stopping the recording.

class _FakeMic extends RecordPlatform {
  final sound = StreamController<Uint8List>.broadcast();

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;
  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async => sound.stream;
  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  Future<bool> isRecording(String recorderId) async => false;
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  Future<void> cancel(String recorderId) async {}
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLive extends LiveConnection {
  final _done = Completer<void>();
  bool ended = false;
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async {
    ended = true;
    close();
  }

  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> load([Map<String, Object> prefs = const {}]) async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'batteryGuideShown': true,
      'plan': 'paid',
      ...prefs,
    });
    await Settings.instance.load();
    Settings.instance
      ..quickLang = 'vi'
      ..mixLang = 'vi+ja';
  }

  group('while recording', () {
    late Directory dir;
    late _FakeMic mic;

    /// Language of each live session, in order, and the sessions.
    final langs = <String>[];
    final sessions = <_FakeLive>[];

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('mn_lang');
      await load();
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
      RecordPlatform.instance = mic = _FakeMic();
      KeepAlive.instance = KeepAlive(NoServiceBackend());
      SystemAudio.instance.supportedForTest = false;
      // Where language packs are looked for.
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir.path,
      );
      langs.clear();
      sessions.clear();
      RecordScreen.connectForTest =
          (provider, key, {language = 'auto', terms = const []}) {
            langs.add(language);
            final c = _FakeLive();
            sessions.add(c);
            return c;
          };
    });
    tearDown(() {
      RecordScreen.connectForTest = null;
      SystemAudio.instance.supportedForTest = null;
      RecordScreen.activeId = null;
      dir.deleteSync(recursive: true);
    });

    /// A tenth of a second of someone talking.
    final voice = Uint8List.view(
      Int16List.fromList([
        for (var i = 0; i < 1600; i++) i % 80 < 40 ? 6000 : -6000,
      ]).buffer,
    );

    /// Lets timers and real files move on, with someone talking.
    Future<void> settle(WidgetTester tester, [int ms = 400]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        mic.sound.add(voice);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Meeting saved() => Meeting.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(
          dir
              .listSync(recursive: true)
              .whereType<File>()
              .firstWhere((f) => f.path.endsWith('meeting.json'))
              .readAsStringSync(),
        ) as Map,
      ),
    );

    Future<void> open(WidgetTester tester, String lang) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RecordScreen(
            setup: RecordSetup(
              meetingType: 'general',
              meetingLang: lang,
              outputLang: 'vi',
              source: 'mic',
            ),
          ),
        ),
      );
      for (var i = 0; i < 40 && langs.isEmpty; i++) {
        await settle(tester, 100);
      }
      await settle(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }

    /// Opens the board, ticks [codes] with the meeting going on, and closes
    /// it with its button, or by going back.
    Future<void> tick(
      WidgetTester tester,
      List<String> codes, {
      bool done = true,
    }) async {
      await tester.tap(find.byType(LangBoardButton));
      await settle(tester, 600);
      for (final c in codes) {
        await tester.ensureVisible(find.byKey(ValueKey('board-$c')));
        await settle(tester, 300);
        await tester.tap(find.byKey(ValueKey('board-$c')));
        await settle(tester, 100);
      }
      if (done) {
        await tester.tap(find.byKey(const ValueKey('board-done')));
      } else {
        await tester.binding.handlePopRoute();
      }
      await settle(tester, 800);
      expect(find.byType(LangBoard), findsNothing);
    }

    for (final provider in ['gemini', 'soniox', 'assemblyai']) {
      testWidgets('$provider: ticking a second language goes on in both', (
        tester,
      ) async {
        await Settings.instance.set('liveStt', provider);
        await Settings.instance.setKey(Settings.keyFor(provider), 'k');
        await open(tester, 'vi');
        expect(langs, ['vi']);
        // Past the first seconds, where a change replaces the start language.
        await settle(tester, 3200);
        await tick(tester, ['ja']);
        // The old session gives back its last words; a new one hears both.
        expect(sessions.first.ended, isTrue);
        expect(langs, ['vi', 'vi+ja']);
        final m = saved();
        expect(m.meetingLang, 'vi');
        expect(m.langAt(1), 'vi');
        expect(m.langSwitches.single.lang, 'vi+ja');
        expect(m.langAt(60), 'vi+ja');
        expect(m.wholeLang, 'vi+ja');
        // And back to one.
        await settle(tester, 3200);
        await tick(tester, ['ja']);
        expect(langs.last, 'vi');
        expect(saved().langSwitches.map((x) => x.lang), ['vi+ja', 'vi']);
        await close(tester);
        await Settings.instance.setKey(Settings.keyFor(provider), '');
      });
    }

    testWidgets('several ticks are one change, when the board closes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Free: no draft summary button, which the wide test font has no room
      // for on this size.
      await Settings.instance.set('plan', 'free');
      await Settings.instance.set('liveStt', 'gemini');
      await Settings.instance.setKey(ApiKey.gemini, 'k');
      await open(tester, 'en');
      await settle(tester, 3200);
      // Everything fits a small phone, with full-size buttons.
      expect(tester.takeException(), isNull);
      // The name of the stop button stands below that button.
      expect(
        tester.getCenter(find.text(t('stop_and_process'))).dx,
        closeTo(tester.getCenter(find.byIcon(Icons.stop)).dx, 1),
      );
      await tick(tester, ['ja', 'ko', 'zh', 'vi'], done: false);
      expect(langs, ['en', 'vi+ja+en+ko+zh']);
      expect(saved().langSwitches.single.lang, 'vi+ja+en+ko+zh');
      expect(find.text('VI+JA+EN+KO+ZH'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The next recording starts in the same languages.
      expect(Settings.instance.quickLang, 'vi+ja+en+ko+zh');
      // Closed without a change: the live session goes on.
      await tick(tester, []);
      await tick(tester, ['vi', 'vi']);
      expect(langs, hasLength(2));
      await close(tester);
      await Settings.instance.setKey(ApiKey.gemini, '');
    });

    testWidgets('says who transcribes each time that changes', (tester) async {
      await Settings.instance.set('plan', 'paid');
      await Settings.instance.set('liveStt', 'soniox');
      await Settings.instance.setKey(ApiKey.soniox, 'k');
      addTearDown(() => Settings.instance.setKey(ApiKey.soniox, ''));
      var up = true;
      final service = <_FakeLive>[];
      RecordScreen.connectForTest =
          (provider, key, {language = 'auto', terms = const []}) {
            langs.add(language);
            final c = _FakeLive();
            if (provider == 'soniox') {
              if (!up) c.close();
              service.add(c);
            }
            return c;
          };
      await open(tester, 'vi');
      final gone = t('live_on_device').replaceAll('{p}', 'Soniox');
      final back = t('live_back_online').replaceAll('{p}', 'Soniox');
      Finder snack(String x) =>
          find.descendant(of: find.byType(SnackBar), matching: find.text(x));

      /// Sound comes faster than it would, so that seconds pass sooner.
      Future<void> until(Finder f, {bool quiet = false}) async {
        for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
          for (var k = 0; k < 4; k++) {
            mic.sound.add(quiet ? Uint8List(3200) : voice);
          }
          await settle(tester, 100);
        }
      }

      expect(find.byType(SnackBar), findsNothing);
      up = false;
      service.last.close();
      await until(snack(gone));
      expect(snack(gone), findsOneWidget);
      // It also stays on the screen for as long as it is so.
      expect(find.byKey(const ValueKey('live_on_device')), findsOneWidget);
      up = true;
      await until(snack(back), quiet: true);
      expect(snack(back), findsOneWidget);
      expect(find.byKey(const ValueKey('live_on_device')), findsNothing);
      await close(tester);
    });
  });
}
