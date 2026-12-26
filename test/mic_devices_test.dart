import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/screens/mic_picker.dart';
import 'package:meetnote/services/mic_devices.dart';
import 'package:meetnote/services/recorder.dart';
import 'package:meetnote/settings.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _own = InputDevice(
  id: '15:bottom',
  label: 'SM-S918B',
  type: InputDeviceType.builtIn,
);
const _usb = InputDevice(
  id: '22:card=1;device=0',
  label: 'USB-Audio - DJI MIC MINI',
  type: InputDeviceType.usb,
);
const _wired = InputDevice(
  id: '3:',
  label: 'SM-S918B',
  type: InputDeviceType.wiredHeadset,
);
const _bt = InputDevice(
  id: '7:AA',
  label: 'Buds',
  type: InputDeviceType.bluetoothSco,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    await Settings.instance.load();
    phoneForTest = true;
  });
  tearDown(() {
    phoneForTest = null;
    MicLister.listForTest = null;
  });

  test('a phone takes a plugged-in microphone by itself, USB first', () {
    expect(chooseMic([_own], choice: ''), isNull);
    expect(chooseMic([_own, _wired], choice: ''), _wired);
    expect(chooseMic([_own, _wired, _usb], choice: ''), _usb);
    // Bluetooth records in call quality: only when asked for.
    expect(chooseMic([_own, _bt], choice: ''), isNull);
    expect(chooseMic([_own, _bt], choice: micKey(_bt)), _bt);
    expect(chooseMic([_own, _usb], choice: '', failed: {_usb.id}), isNull);
  });

  test('a chosen microphone is found again on another port, and its absence '
      'never leaves the recording without one', () {
    final moved = InputDevice(
      id: '22:card=2;device=0',
      label: _usb.label,
      type: _usb.type,
    );
    expect(chooseMic([_own, _wired, moved], choice: micKey(_usb)), moved);
    expect(chooseMic([_own, _wired], choice: micKey(_usb)), _wired);
    expect(chooseMic([_own, _usb], choice: builtInMic), _own);
    expect(chooseMic([_own, _usb], choice: '{broken'), _usb);
  });

  test('a computer keeps the Windows microphone, except one plugged in while '
      'recording', () {
    phoneForTest = false;
    expect(chooseMic([_own, _usb], choice: ''), isNull);
    expect(chooseMic([_own, _usb], choice: '', before: {_own.id}), _usb);
    expect(
      chooseMic([_own, _usb], choice: '', before: {_own.id, _usb.id}),
      isNull,
    );
    expect(chooseMic([_own, _usb], choice: micKey(_usb)), _usb);
  });

  test('names and options', () {
    expect(micName(_usb), 'DJI MIC MINI');
    expect(micName(_wired), t('mic_dev_wired'));
    expect(micOptions([_own, _own, _usb], '').keys, [
      '',
      builtInMic,
      micKey(_usb),
    ]);
    expect(
      micOptions([_own], micKey(_usb))[micKey(_usb)],
      'DJI MIC MINI (chưa cắm)',
    );
  });

  test('the recorder gets the microphone, without the phone filters, and '
      'goes on when it is unplugged', () {
    RecordConfig cfg(InputDevice? d) => MeetingRecorder.configFor(
      extension: 'ogg',
      micMode: 'near',
      quality: 'standard',
      bluetooth: micOverBluetooth(d),
      device: d,
    );
    expect(cfg(_usb).device, _usb);
    expect(cfg(_usb).noiseSuppress, isFalse);
    expect(cfg(_usb).echoCancel, isFalse);
    expect(cfg(_own).noiseSuppress, isTrue);
    expect(cfg(null).audioRouteChange, AudioRouteChangeMode.follow);
    expect(cfg(_bt).androidConfig.manageBluetooth, isTrue);
    expect(cfg(_usb).androidConfig.manageBluetooth, isFalse);
  });

  testWidgets('the tile appears once a microphone is plugged in, and the '
      'choice is kept', (tester) async {
    var mics = [_own];
    MicLister.listForTest = () async => mics;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MicTile())));
    await tester.pump();
    expect(find.byKey(const ValueKey('mic_tile')), findsNothing);
    mics = [_own, _usb];
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('DJI MIC MINI'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mic_tile')));
    await tester.pumpAndSettle();
    expect(find.text(t('mic_dev_tips')), findsOneWidget);
    await tester.tap(find.text(t('mic_dev_builtin')));
    await tester.pumpAndSettle();
    expect(Settings.instance.micDevice, builtInMic);
    await Settings.instance.load();
    expect(Settings.instance.micDevice, builtInMic);
    expect(find.text(t('mic_dev_builtin')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
