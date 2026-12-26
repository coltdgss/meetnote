import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/live_transcript_view.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/services/keep_alive.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/mic_devices.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/record_presets.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every recording starts with the microphone and the device sound; when the
/// device sound is refused, the microphone goes on alone.

/// A microphone that sends what the test gives it.
class _FakeMic extends RecordPlatform {
  final sound = StreamController<Uint8List>.broadcast();

  /// The microphone of every opening, and one that refuses to open.
  final opened = <String?>[];
  String? broken;

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;
  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async {
    opened.add(config.device?.id);
    if (broken != null && config.device?.id == broken) {
      throw PlatformException(code: 'record');
    }
    return sound.stream;
  }

  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  Future<bool> isRecording(String recorderId) async => false;
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  Future<void> cancel(String recorderId) async {}
  @override
  Future<void> pause(String recorderId) async {}
  @override
  Future<void> resume(String recorderId) async {}
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Live transcription that hears nothing.
class _Silent extends LiveConnection {
  @override
  Future<void> open() async {}
  @override
  void send(Uint8List pcm) {}
  @override
  Future<void> end() async {}
  @override
  void close() {}
  @override
  Future<void> get done => Completer<void>().future;
}

RecordSetup _setup(String source) => RecordSetup(
  meetingType: 'general',
  meetingLang: 'vi',
  outputLang: 'vi',
  source: source,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const deviceSound = MethodChannel('meetnote/system_audio');

  Future<void> load([Map<String, Object> prefs = const {}]) async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'liveStt': 'off',
      ...prefs,
    });
    await Settings.instance.load();
  }

  test('both, unless the device cannot record its own sound', () {
    expect(startSource(true), 'both');
    expect(startSource(false), 'mic');
  });

  test('a source chosen in an older version no longer counts', () async {
    await load({
      'audioSource': 'mic',
      'audioSourceMigrated': true,
      'presets':
          '[{"id":"1","name":"A","type":"general","lang":"vi","out":"vi",'
          '"source":"mic","mic":"far"}]',
      'lastPreset': '1',
    });
    final past = Meeting(
      id: 'a',
      title: '# x',
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
      audioFile: 'a.wav',
      status: MeetingStatus.done,
      soundSource: 'mic',
    );
    final setup = suggestFor([past]).toSetup(source: startSource(true));
    // Saved sets from before still load, without their source.
    expect(applyLastPreset(setup)?.name, 'A');
    expect(Settings.instance.presets.single, isA<RecordPreset>());
    final prep = MeetingPrep.fromJson({'id': 'p', 'source': 'mic'});
    applyDuePrep(setup, prep: prep);
    expect(setup.source, 'both');
  });

  test('one source picked for a prepared meeting is kept for it', () {
    final prep = MeetingPrep.fromJson(
      (MeetingPrep(id: 'p')..source = 'system').toJson(),
    );
    final setup = _setup('both');
    applyDuePrep(setup, prep: prep);
    expect(setup.source, 'system');
  });

  group('recording screen', () {
    late Directory dir;

    /// What the device answers to "record the device sound?".
    late Object answer;
    late bool capturing;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('mn_src');
      await load({'batteryGuideShown': true});
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
      RecordPlatform.instance = _FakeMic();
      // Its queue belongs to the test it was made in.
      KeepAlive.instance = KeepAlive(NoServiceBackend());
      SystemAudio.instance.supportedForTest = true;
      capturing = true;
      messenger.setMockMethodCallHandler(deviceSound, (call) async {
        switch (call.method) {
          case 'start':
            if (answer is Exception) throw answer;
            return answer;
          case 'capturing':
            return capturing;
          case 'read':
            return Uint8List(3200);
        }
        return null;
      });
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(deviceSound, null);
      SystemAudio.instance.supportedForTest = null;
      RecordScreen.activeId = null;
      dir.deleteSync(recursive: true);
    });

    /// Lets timers and real files move on.
    Future<void> settle(WidgetTester tester, [int ms = 400]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// The meetings on disk.
    List<Meeting> saved() => [
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('meeting.json'))
          Meeting.fromJson(
            Map<String, dynamic>.from(jsonDecode(f.readAsStringSync()) as Map),
          ),
    ];

    String source(String s) => '${t('sound_source')}: ${t('source_$s')}';

    Future<void> open(WidgetTester tester, RecordSetup? setup) async {
      await tester.pumpWidget(MaterialApp(home: RecordScreen(setup: setup)));
      // Until it records or says why not.
      for (var i = 0; i < 60; i++) {
        await settle(tester, 100);
        if (find.text('0:00').evaluate().isEmpty) break;
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }

    testWidgets('without any choice both are recorded', (tester) async {
      answer = true;
      await open(tester, null);
      expect(find.text(source('both')), findsOneWidget);
      expect(find.byKey(const ValueKey('device_sound_add')), findsNothing);
      expect(saved().single.soundSource, 'both');
      await close(tester);
    });

    for (final (name, no) in [
      ('refused', false as Object),
      ('failing', PlatformException(code: 'system_audio')),
    ]) {
      testWidgets('device sound $name: the microphone goes on, and it can be '
          'added later', (tester) async {
        answer = no;
        await open(tester, _setup('both'));
        // Recording, not an error page.
        expect(find.text(t('recording')), findsOneWidget);
        expect(find.text(t('device_sound_off')), findsOneWidget);
        expect(saved().single.soundSource, 'mic');

        answer = true;
        await tester.tap(find.byKey(const ValueKey('device_sound_add')));
        await settle(tester, 1500);
        expect(find.text(source('both')), findsOneWidget);
        expect(find.text(t('device_sound_off')), findsNothing);
        expect(saved().single.soundSource, 'both');
        await close(tester);
      });
    }

    testWidgets('refused on a small phone with live text: all fits', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await Settings.instance.set('liveStt', 'gemini');
      await Settings.instance.setKey(ApiKey.gemini, 'k');
      answer = false;
      await open(tester, _setup('both'));
      expect(find.byType(LiveTranscriptView), findsOneWidget);
      expect(find.text(t('device_sound_off')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
      await Settings.instance.setKey(ApiKey.gemini, '');
    });

    testWidgets('the details fold back into their button', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await Settings.instance.set('liveStt', 'gemini');
      await Settings.instance.setKey(ApiKey.gemini, 'k');
      RecordScreen.connectForTest = (_, _, {language = '', terms = const []}) =>
          _Silent();
      addTearDown(() => RecordScreen.connectForTest = null);
      answer = true;
      await open(tester, _setup('both'));
      final panel = find.byKey(const ValueKey('rec_details_panel'));
      final button = find.byKey(const ValueKey('rec_details'));
      expect(panel, findsNothing);

      // The button opens and closes them.
      await tester.tap(button);
      await tester.pump();
      expect(panel, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(panel, findsNothing);

      // The touch that closes them still does its own work.
      await tester.tap(button);
      await tester.pump();
      await tester.tap(find.byTooltip(t('pause')));
      await settle(tester);
      expect(panel, findsNothing);
      expect(find.byTooltip(t('resume')), findsOneWidget);
      await tester.tap(find.byTooltip(t('resume')));
      await settle(tester);

      // A scroll of the text, or the title bar, is "elsewhere".
      final text = find.byKey(const ValueKey('live_text'));
      for (final away in [
        () => tester.dragFrom(
          tester.getBottomLeft(text) + const Offset(40, -260),
          const Offset(0, 60),
        ),
        () => tester.tapAt(const Offset(200, 20)),
      ]) {
        await tester.tap(button);
        await tester.pump();
        expect(panel, findsOneWidget);
        await away();
        await tester.pump();
        expect(panel, findsNothing);
      }

      // Left alone they go by themselves, but not under an open dialog.
      await tester.tap(button);
      await tester.pump();
      await tester.tap(
        find.descendant(of: panel, matching: find.byType(ActionChip)).first,
      );
      await settle(tester);
      await tester.pump(LiveTranscriptView.controlsFor);
      await tester.pump();
      expect(panel, findsOneWidget);
      Navigator.of(tester.element(panel)).pop();
      await settle(tester);
      expect(panel, findsOneWidget);
      await tester.pump(LiveTranscriptView.controlsFor);
      await tester.pump();
      expect(panel, findsNothing);
      await close(tester);
      await Settings.instance.setKey(ApiKey.gemini, '');
    });

    testWidgets('device sound that ends by itself is told', (tester) async {
      answer = true;
      await open(tester, _setup('both'));
      capturing = false;
      await settle(tester, 1500);
      expect(find.text(t('device_sound_lost')), findsOneWidget);
      // Part of the meeting has it.
      expect(saved().single.soundSource, 'both');
      await close(tester);
    });

    testWidgets('a microphone plugged in while recording takes over, and '
        'unplugging it does not stop the recording', (tester) async {
      const own = InputDevice(
        id: 'own',
        label: 'Phone',
        type: InputDeviceType.builtIn,
      );
      const usb = InputDevice(
        id: 'usb',
        label: 'DJI MIC MINI',
        type: InputDeviceType.usb,
      );
      final mic = RecordPlatform.instance as _FakeMic;
      var mics = [own];
      phoneForTest = true;
      MicLister.listForTest = () async => mics;
      addTearDown(() {
        phoneForTest = null;
        MicLister.listForTest = null;
      });
      answer = true;
      await open(tester, _setup('both'));
      expect(mic.opened, [null]);
      expect(find.text(t('mic_dev_builtin')), findsOneWidget);

      mics = [own, usb];
      await settle(tester, 4000);
      expect(mic.opened.last, 'usb');
      expect(find.text('DJI MIC MINI'), findsOneWidget);
      final n = mic.opened.length;

      // The recorder itself moves to the phone's microphone.
      mics = [own];
      await settle(tester, 4000);
      expect(find.text(t('mic_dev_builtin')), findsOneWidget);
      expect(find.text(t('mic_dev_lost')), findsOneWidget);
      expect(mic.opened.skip(n), everyElement(isNull));

      // One that does not open is tried once, not over and over.
      mic.broken = 'usb';
      mics = [own, usb];
      await settle(tester, 9000);
      expect(mic.opened.skip(n).where((x) => x == 'usb'), hasLength(1));
      expect(find.text(t('mic_dev_builtin')), findsOneWidget);
      expect(find.text(t('recording')), findsOneWidget);
      await close(tester);
    });

    testWidgets('a plugged-in microphone that fails at the start: the phone '
        'records', (tester) async {
      const usb = InputDevice(id: 'usb', label: 'X', type: InputDeviceType.usb);
      final mic = RecordPlatform.instance as _FakeMic..broken = 'usb';
      phoneForTest = true;
      MicLister.listForTest = () async => [usb];
      addTearDown(() {
        phoneForTest = null;
        MicLister.listForTest = null;
      });
      answer = true;
      await open(tester, _setup('both'));
      expect(mic.opened, ['usb', null]);
      expect(find.text(t('recording')), findsOneWidget);
      await close(tester);
    });

    testWidgets('device sound alone, refused, starts nothing', (tester) async {
      answer = false;
      await open(tester, _setup('system'));
      expect(find.text(t('system_audio_denied')), findsOneWidget);
      expect(saved(), isEmpty);
      await close(tester);
    });
  });
}
