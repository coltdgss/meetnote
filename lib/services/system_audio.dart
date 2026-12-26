import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../l10n.dart';
import '../platform.dart';
import 'channel_split.dart';
import 'wav_writer.dart';

/// Where a recording takes its sound from.
///  - mic: the microphone only (a meeting in the room).
///  - system: what the device plays (an online meeting or class heard
///    through speakers or headphones).
///  - both: the two mixed, for an online meeting where you also speak. The
///    microphone's echo of the loudspeakers is turned down, and how loud
///    each side was is kept, so "me" and "the others" can be told apart.
enum SoundSource {
  mic,
  system,
  both;

  static SoundSource parse(String v) =>
      values.firstWhere((s) => s.name == v, orElse: () => mic);

  bool get usesMic => this != system;
  bool get usesSystem => this != mic;
}

/// Sound sources a device can record; [systemOk]: also its own sound.
Set<String> soundSources(bool systemOk) => {
  SoundSource.mic.name,
  if (systemOk) ...[SoundSource.system.name, SoundSource.both.name],
};

/// What every recording starts with: microphone and device sound together,
/// whatever was picked before. One source alone is picked for one recording
/// at a time. Only a device that cannot record its own sound uses the
/// microphone alone.
String startSource(bool systemOk) =>
    (systemOk ? SoundSource.both : SoundSource.mic).name;

/// Records what the device plays (Zoom, Teams, Slack, a browser...), as
/// 16 kHz mono 16-bit PCM, through the native channel "meetnote/system_audio":
/// WASAPI loopback on Windows, playback capture on Android 10+.
class SystemAudio {
  SystemAudio._();
  static final instance = SystemAudio._();

  static const _channel = MethodChannel('meetnote/system_audio');
  Timer? _poll;
  StreamController<Uint8List>? _out;
  bool? _supported;

  @visibleForTesting
  set supportedForTest(bool? v) => _supported = v;

  /// Whether this device can record its own sound at all.
  Future<bool> supported() async {
    if (_supported != null) return _supported!;
    if (!isAndroid && !Platform.isWindows) return _supported = false;
    try {
      return _supported =
          await _channel.invokeMethod<bool>('supported') ?? false;
    } catch (_) {
      return _supported = false;
    }
  }

  /// Starts recording device sound. On Android this shows the system's
  /// "start recording or casting" question; returns null if the user said no.
  Future<Stream<Uint8List>?> start() async {
    await stop();
    final ok =
        await _channel.invokeMethod<bool>('start', {
          'channel': t('notif_channel_sound'),
          'text': t('notif_sound_text'),
        }) ??
        false;
    if (!ok) return null;
    final out = StreamController<Uint8List>();
    _out = out;
    _poll = Timer.periodic(const Duration(milliseconds: 100), (_) async {
      try {
        final pcm = await _channel.invokeMethod<Uint8List>('read');
        if (pcm != null && pcm.isNotEmpty && !out.isClosed) out.add(pcm);
      } catch (_) {}
    });
    return out.stream;
  }

  /// Whether device sound is still being captured. Android ends it by itself
  /// when the user stops sharing, or on some versions locks the screen;
  /// Windows does not answer, and never does so.
  Future<bool> capturing() async {
    try {
      return await _channel.invokeMethod<bool>('capturing') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> stop() async {
    _poll?.cancel();
    _poll = null;
    final out = _out;
    _out = null;
    if (out != null) {
      await out.close();
      await _channel.invokeMethod('stop').catchError((_) {});
    }
  }
}

/// Mixes microphone and device sound (both 16 kHz mono 16-bit) into one
/// stream, keeping them in time.
///
/// Device sound arrives in bursts, and not at all while nothing plays, so
/// it is queued and padded with silence. The microphone, when used, sets the
/// pace; without it a clock does ([tick]).
class PcmMixer {
  PcmMixer({this.maxLagBytes = 16000 * 2});

  /// Device sound older than this is dropped, so a stall never delays it.
  final int maxLagBytes;
  final _system = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);

  /// Bytes of device sound waiting to be mixed.
  int get queued => _pending.length + _system.length;

  void addSystem(Uint8List pcm) {
    _system.add(pcm);
    if (queued > maxLagBytes * 2) {
      _flatten();
      _pending = Uint8List.sublistView(
        _pending,
        (_pending.length - maxLagBytes) & ~1,
      );
    }
  }

  void _flatten() {
    if (_system.isEmpty) return;
    final b = BytesBuilder(copy: false)
      ..add(_pending)
      ..add(_system.takeBytes());
    _pending = b.takeBytes();
  }

  /// Level of the device sound in the last chunk mixed, in dBFS, so a
  /// meeting that plays somewhere the recording cannot hear is noticed.
  double systemDb = -160;

  Uint8List _takeSystem(int n) {
    _flatten();
    final take = n < _pending.length ? n : _pending.length;
    final out = Uint8List(n);
    out.setRange(0, take, _pending);
    _pending = Uint8List.sublistView(_pending, take);
    systemDb = pcmDb(out);
    return out;
  }

  /// Mixes a microphone chunk with the same length of device sound.
  Uint8List mixMic(Uint8List mic) => mix(mic).mixed;

  /// Mixes a microphone chunk with the same length of device sound, and
  /// gives the two sides too, so they can be kept apart. With [gate], the
  /// microphone is turned down where it only hears the loudspeakers, before
  /// it is mixed.
  ({Uint8List mic, Uint8List system, Uint8List mixed}) mix(
    Uint8List mic, {
    EchoGate? gate,
  }) {
    final n = mic.length & ~1;
    final sys = _takeSystem(n);
    final clean = gate == null
        ? Uint8List.sublistView(mic, 0, n)
        : gate.process(Uint8List.sublistView(mic, 0, n), sys, ahead: _ahead());
    final a = ByteData.sublistView(clean);
    final b = ByteData.sublistView(sys);
    final out = Uint8List(n);
    final o = ByteData.sublistView(out);
    for (var i = 0; i < n; i += 2) {
      final v = a.getInt16(i, Endian.little) + b.getInt16(i, Endian.little);
      o.setInt16(
        i,
        v < -32768 ? -32768 : (v > 32767 ? 32767 : v),
        Endian.little,
      );
    }
    return (mic: clean, system: sys, mixed: out);
  }

  /// Loudness (mean square) of the next 300 ms of device sound already
  /// received: when it arrives late, the microphone heard it first.
  double _ahead() {
    _flatten();
    final n = math.min(_pending.length, 16000 * 2 * 3 ~/ 10) & ~1;
    var peak = 0.0;
    for (var at = 0; at < n; at += 320) {
      final e = pcmEnergy(
        Uint8List.sublistView(_pending, at, math.min(n, at + 320)),
      );
      if (e > peak) peak = e;
    }
    return peak;
  }

  /// Device sound only: the next [bytes] of it, silence where none came.
  Uint8List tick(int bytes) => _takeSystem(bytes & ~1);

  void clear() {
    _system.clear();
    _pending = Uint8List(0);
    systemDb = -160;
  }
}
