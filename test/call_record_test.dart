import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/call_guide.dart';
import 'package:meetnote/services/mic_watch.dart';
import 'package:meetnote/services/recorder.dart';
import 'package:meetnote/settings.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const mic = MethodChannel('meetnote/mic');
  final calls = <String>[];

  setUp(() async {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mic, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'status' => {
              'inCall': true,
              'silenced': false,
              'speaker': false,
              'callHelper': true,
            },
            'openCallHelper' => true,
            _ => false,
          };
        });
    await Settings.instance.load();
    MeetingRecorder.callHelper = false;
  });

  tearDown(() => MeetingRecorder.callHelper = false);

  test('with the call helper on, recording uses the input Android keeps '
      'open during calls, without echo cancelling', () {
    RecordConfig cfg(String mode) => MeetingRecorder.configFor(
      extension: 'ogg',
      micMode: mode,
      quality: 'standard',
      bluetooth: false,
    );
    expect(cfg('near').androidConfig.audioSource, AndroidAudioSource.mic);
    expect(cfg('near').echoCancel, isTrue);
    MeetingRecorder.callHelper = true;
    for (final mode in ['near', 'room']) {
      expect(
        cfg(mode).androidConfig.audioSource,
        AndroidAudioSource.voiceRecognition,
        reason: mode,
      );
      // The other side of the call comes from the loudspeaker.
      expect(cfg(mode).echoCancel, isFalse, reason: mode);
    }
    // Voice samples stay as they were, so voice matching is unchanged.
    expect(
      MeetingRecorder.sampleConfig(
        micMode: 'near',
        bluetooth: false,
      ).androidConfig.audioSource,
      AndroidAudioSource.mic,
    );
  });

  test('microphone status carries the loudspeaker and helper state', () async {
    final s = await MicPlatform.status();
    expect(s.inCall, isTrue);
    expect(s.speaker, isFalse);
    expect(s.callHelper, isTrue);
  });

  testWidgets('call guide opens Accessibility settings and lists the apps', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: CallGuideScreen()));
    await tester.pumpAndSettle();
    // Not Android in tests: shown as off, with the button to turn it on.
    expect(find.text(t('call_helper_off')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('call_helper_enable')));
    await tester.pumpAndSettle();
    expect(calls, contains('openCallHelper'));
    for (final app in ['Zalo', 'Zoom', 'Google Meet', 'Lark', 'Teams']) {
      expect(t('call_guide_apps_b'), contains(app));
    }
  });
}
