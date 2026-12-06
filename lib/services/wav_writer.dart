import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 16 kHz mono 16-bit audio, the format live transcription streams.
const liveSampleRate = 16000;
const _bytesPerSecond = liveSampleRate * 2;

/// The 44-byte header of a PCM WAV file holding [dataBytes] bytes of sound.
Uint8List wavHeader(int dataBytes, {int rate = liveSampleRate}) {
  final b = ByteData(44);
  void tag(int o, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, dataBytes, Endian.little);
  return b.buffer.asUint8List();
}

/// Writes microphone sound to a WAV file as it arrives. The header is
/// rewritten every few seconds, so the file stays playable even if the phone
/// stops the app in the middle of a meeting.
class WavWriter {
  WavWriter(this.path);
  final String path;
  RandomAccessFile? _f;
  int _bytes = 0;
  int _sinceHeader = 0;
  Future<void> _queue = Future.value();

  /// Seconds of sound written so far.
  double get seconds => _bytes / _bytesPerSecond;

  Future<void> open() async {
    _f = await File(path).open(mode: FileMode.write);
    await _f!.writeFrom(wavHeader(0));
  }

  /// Adds little-endian 16-bit samples. Calls are written in order.
  Future<void> add(Uint8List pcm) {
    final f = _f;
    if (f == null || pcm.isEmpty) return _queue;
    _bytes += pcm.length;
    _sinceHeader += pcm.length;
    final fixHeader = _sinceHeader >= _bytesPerSecond * 5;
    if (fixHeader) _sinceHeader = 0;
    final size = _bytes;
    return _queue = _queue.then((_) async {
      await f.writeFrom(pcm);
      if (fixHeader) await _writeHeader(f, size);
    });
  }

  Future<void> _writeHeader(RandomAccessFile f, int size) async {
    final pos = await f.position();
    await f.setPosition(0);
    await f.writeFrom(wavHeader(size));
    await f.setPosition(pos);
  }

  Future<void> close() async {
    final f = _f;
    if (f == null) return;
    _f = null;
    await _queue;
    await _writeHeader(f, _bytes);
    await f.close();
  }
}

/// Copies [start]..[end] seconds of a WAV file written by [WavWriter] into a
/// new WAV file at [outPath]. Used to transcribe the parts live
/// transcription missed.
Future<File> sliceWav(
  String path,
  double start,
  double end,
  String outPath,
) async {
  final src = await File(path).open();
  try {
    final total = await src.length() - 44;
    int at(double s) =>
        ((s * _bytesPerSecond).round() & ~1).clamp(0, total < 0 ? 0 : total);
    final a = at(start);
    final b = at(end);
    await src.setPosition(44 + a);
    final pcm = await src.read(b - a);
    final out = File(outPath);
    await out.writeAsBytes([...wavHeader(pcm.length), ...pcm], flush: true);
    return out;
  } finally {
    await src.close();
  }
}

/// Loudness of 16-bit samples in dBFS (-160..0), like the recorder reports.
double pcmDb(Uint8List pcm) {
  if (pcm.length < 2) return -160;
  final d = ByteData.sublistView(pcm);
  var peak = 0;
  for (var i = 0; i + 1 < pcm.length; i += 2) {
    final v = d.getInt16(i, Endian.little).abs();
    if (v > peak) peak = v;
  }
  if (peak == 0) return -160;
  return 20 * math.log(peak / 32768.0) / math.ln10;
}

/// Samples (-1..1) of [start]..[end] seconds of a WAV file written by
/// [WavWriter], read without loading the whole file.
Future<Float32List> readWavRange(String path, double start, double end) async {
  final f = await File(path).open();
  try {
    final total = await f.length() - 44;
    int at(double s) =>
        ((s * _bytesPerSecond).round() & ~1).clamp(0, total < 0 ? 0 : total);
    final a = at(start);
    final b = at(end);
    await f.setPosition(44 + a);
    final bytes = await f.read(b - a);
    final d = ByteData.sublistView(bytes);
    final out = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = d.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  } finally {
    await f.close();
  }
}
