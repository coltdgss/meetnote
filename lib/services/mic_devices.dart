import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../l10n.dart';
import '../platform.dart';
import '../settings.dart';

/// Which microphone a recording uses: the device's own, or one plugged in
/// (a clip-on or wireless microphone's receiver on USB, one on the 3.5 mm
/// jack).
///
/// Settings.micDevice holds the user's choice:
///  - empty: chosen by itself, see [chooseMic];
///  - [builtInMic]: the phone's own microphone, whatever is plugged in;
///  - else one microphone, as written by [micKey].
const builtInMic = 'builtin';

/// Phones and computers name and route microphones differently.
bool get _phone => phoneForTest ?? isAndroid;

@visibleForTesting
bool? phoneForTest;

/// Kinds of plugged-in microphone a phone uses by itself, best first.
/// Bluetooth is left out: it records in phone-call quality.
const _pluggedIn = [
  InputDeviceType.usb,
  InputDeviceType.wiredHeadset,
  InputDeviceType.lineIn,
];

bool isBluetoothMic(InputDevice d) =>
    d.type == InputDeviceType.bluetoothSco ||
    d.type == InputDeviceType.bluetoothLe;

/// [d] as kept in Settings. Without the id, which can change with the port
/// it is plugged into.
String micKey(InputDevice d) =>
    jsonEncode({'label': d.label, 'type': d.type.name});

({String label, String type})? _parse(String choice) {
  if (choice.isEmpty || choice == builtInMic) return null;
  try {
    final j = jsonDecode(choice) as Map;
    return (label: j['label'] as String, type: j['type'] as String);
  } catch (_) {
    return null;
  }
}

/// The microphone among [mics] to record from; null leaves it to the
/// device. A chosen microphone that is not plugged in counts as no choice,
/// so the recording always goes on with something.
///
/// By itself a phone takes a plugged-in microphone. A computer keeps the one
/// set in Windows, since its USB microphones are often a webcam's, except
/// one plugged in while recording: not in [before], the ids seen at the
/// start. [failed] holds the ids of those that would not open.
InputDevice? chooseMic(
  List<InputDevice> mics, {
  required String choice,
  Set<String>? before,
  Set<String> failed = const {},
}) {
  final usable = [
    for (final d in mics)
      if (!failed.contains(d.id)) d,
  ];
  if (choice == builtInMic) {
    return usable.where((d) => d.type == InputDeviceType.builtIn).firstOrNull;
  }
  if (_parse(choice) != null) {
    final d = usable.where((d) => micKey(d) == choice).firstOrNull;
    if (d != null) return d;
  }
  if (!_phone) {
    if (before == null) return null;
    return usable
        .where((d) => d.type == InputDeviceType.usb && !before.contains(d.id))
        .firstOrNull;
  }
  for (final type in _pluggedIn) {
    final d = usable.where((d) => d.type == type).firstOrNull;
    if (d != null) return d;
  }
  return null;
}

/// Whether the recorder must open a Bluetooth link for [mic].
bool micOverBluetooth(InputDevice? mic) =>
    mic == null ? Settings.instance.useBluetoothMic : isBluetoothMic(mic);

/// Name of [d] for people; null is the device's own pick.
String micName(InputDevice? d) {
  if (d == null) return t(_phone ? 'mic_dev_builtin' : 'mic_dev_default');
  if (_phone) {
    // Android calls these by the phone's model name.
    if (d.type == InputDeviceType.builtIn) return t('mic_dev_builtin');
    if (d.type == InputDeviceType.wiredHeadset) return t('mic_dev_wired');
  }
  final label = d.label.replaceFirst(RegExp(r'^USB-Audio - '), '').trim();
  return label.isEmpty ? t('mic_dev_usb') : label;
}

/// Microphones the user can pick from, by key. A [choice] not plugged in now
/// stays in the list, marked so.
Map<String, String> micOptions(List<InputDevice> mics, String choice) {
  final out = {
    '': t(_phone ? 'mic_dev_auto' : 'mic_dev_auto_win'),
    if (_phone) builtInMic: t('mic_dev_builtin'),
    for (final d in mics)
      if (!_phone || _pluggedIn.contains(d.type) || isBluetoothMic(d))
        micKey(d): isBluetoothMic(d) ? '${micName(d)} (Bluetooth)' : micName(d),
  };
  if (_parse(choice) case final p? when !out.containsKey(choice)) {
    final name = micName(
      InputDevice(
        id: '',
        label: p.label,
        type: InputDeviceType.fromString(p.type),
      ),
    );
    out[choice] = t('mic_dev_absent').replaceAll('{x}', name);
  }
  return out;
}

/// Lists the microphones connected now; empty when that is not known.
class MicLister {
  AudioRecorder? _rec;

  @visibleForTesting
  static Future<List<InputDevice>> Function()? listForTest;

  /// With [limit], gives up after that long: a recording must not wait.
  Future<List<InputDevice>> list({Duration? limit}) async {
    try {
      if (listForTest case final f?) return await f();
      final mics = (_rec ??= AudioRecorder()).listInputDevices();
      return await (limit == null ? mics : mics.timeout(limit));
    } catch (e) {
      debugPrint('microphones not listed: $e');
      return const [];
    }
  }

  void dispose() {
    final rec = _rec;
    _rec = null;
    if (rec != null) unawaited(rec.dispose().catchError((_) {}));
  }
}
