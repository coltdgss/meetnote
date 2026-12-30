import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide KeepAlive;
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/record_screen.dart';
import 'package:meetnote/screens/recording_host.dart';
import 'package:meetnote/services/keep_alive.dart';
import 'package:meetnote/services/system_audio.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:record_platform_interface/record_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A microphone that takes its time to open.
class _SlowMic extends RecordPlatform {
  final sound = StreamController<Uint8List>.broadcast();
  final opened = Completer<void>();
  bool asked = false, cancelled = false;

  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async =>
      true;
  @override
  Future<bool> isEncoderSupported(String id, AudioEncoder encoder) async =>
      true;
  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async => [];
  @override
  Future<void> start(
    String recorderId,
    RecordConfig config, {
    required String path,
  }) {
    asked = true;
    return opened.future;
  }

  @override
  Stream<RecordState> onStateChanged(String recorderId) => const Stream.empty();
  @override
  Future<void> cancel(String recorderId) async => cancelled = true;
  @override
  Future<bool> isRecording(String recorderId) async => false;
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('back while the microphone opens: nothing goes on recording', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('mn_leave');
    addTearDown(() => dir.deleteSync(recursive: true));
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
    SharedPreferences.setMockInitialValues({
      'uiLang': 'vi',
      'batteryGuideShown': true,
      'liveStt': 'off',
    });
    final mic = _SlowMic();
    RecordPlatform.instance = mic;
    KeepAlive.instance = KeepAlive(NoServiceBackend());
    SystemAudio.instance.supportedForTest = false;
    addTearDown(() => SystemAudio.instance.supportedForTest = null);

    // Real files are written: goes on until [done], however slow the machine.
    Future<void> settle([bool Function()? done]) async {
      for (var i = 0; i < 12 || (done != null && !done() && i < 500); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.runAsync(() async {
      await Settings.instance.load();
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => RecordingFrame(child: child!),
        home: const Scaffold(body: Text('HOME')),
      ),
    );
    unawaited(RecordingHost.instance.start(null));
    await settle(() => mic.asked);
    expect(mic.asked, isTrue);
    expect(find.byType(RecordScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await settle();
    expect(find.byType(RecordScreen), findsNothing);

    // Only now does the microphone open.
    mic.opened.complete();
    await settle(() => mic.cancelled && RecordScreen.activeId == null);
    expect(tester.takeException(), isNull);
    expect(mic.cancelled, isTrue);
    expect(RecordScreen.activeId, isNull);
    final left = await tester.runAsync(MeetingStore.instance.list);
    expect(left, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
