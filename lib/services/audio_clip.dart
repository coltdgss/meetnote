/// Cuts a part of a recording into its own small file, without decoding
/// and re-encoding it, so a long meeting can be sent to a speech model one
/// part at a time.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'wav_writer.dart';

/// Copies [start]..[end] seconds of the recording at [path] into a new file
/// named [outBase] plus an extension; null when that cannot be done here
/// (the caller then sends the whole recording).
typedef ClipAudio = Future<File?> Function(
  String path,
  double start,
  double end,
  String outBase,
);

const _channel = MethodChannel('meetnote/audio');

Future<File?> clipAudio(
  String path,
  double start,
  double end,
  String outBase,
) async {
  final ext = path.split('.').last.toLowerCase();
  try {
    if (ext == 'wav') {
      // Only the app's own WAV (16 kHz mono 16-bit, 44-byte header) is cut
      // by hand; another WAV layout is sent whole.
      if (!await isAppWav(path)) return null;
      return await sliceWav(path, start, end, '$outBase.wav');
    }
    if (!Platform.isAndroid) return null;
    final outExt = switch (ext) {
      'ogg' || 'opus' => 'ogg',
      'm4a' || 'mp4' || 'aac' => 'm4a',
      _ => null,
    };
    if (outExt == null) return null;
    final out = '$outBase.$outExt';
    final ok = await _channel.invokeMethod<bool>('clip', {
      'path': path,
      'out': out,
      'start': start,
      'end': end,
    });
    if (ok != true) return null;
    final f = File(out);
    return await f.exists() && await f.length() > 0 ? f : null;
  } catch (_) {
    return null;
  }
}

/// Whether [path] is a WAV file as [WavWriter] writes it.
Future<bool> isAppWav(String path) async {
  final f = await File(path).open();
  try {
    final h = await f.read(44);
    if (h.length < 44) return false;
    final d = ByteData.sublistView(h);
    String tag(int o) => String.fromCharCodes(h.sublist(o, o + 4));
    return tag(0) == 'RIFF' &&
        tag(8) == 'WAVE' &&
        tag(12) == 'fmt ' &&
        tag(36) == 'data' &&
        d.getUint16(20, Endian.little) == 1 &&
        d.getUint16(22, Endian.little) == 1 &&
        d.getUint32(24, Endian.little) == liveSampleRate &&
        d.getUint16(34, Endian.little) == 16;
  } finally {
    await f.close();
  }
}
