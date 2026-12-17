import 'dart:io';
import 'dart:typed_data';

const sampleRate = 16000;

/// Writes 16 kHz mono PCM16 to a .wav file and keeps the header's sizes
/// up to date every few seconds, so a file cut off by a crash still plays.
class WavWriter {
  WavWriter._(this.path, this._raf);

  final String path;
  final RandomAccessFile _raf;
  int _dataBytes = 0;
  int _sinceHeader = 0;

  int get dataBytes => _dataBytes;
  double get seconds => _dataBytes / 2 / sampleRate;

  static Future<WavWriter> open(String path) async {
    final raf = await File(path).open(mode: FileMode.write);
    await raf.writeFrom(_header(0));
    return WavWriter._(path, raf);
  }

  Future<void> add(Uint8List pcm) async {
    await _raf.writeFrom(pcm);
    _dataBytes += pcm.length;
    _sinceHeader += pcm.length;
    // About every 3 seconds.
    if (_sinceHeader > sampleRate * 2 * 3) {
      _sinceHeader = 0;
      await _fixHeader();
    }
  }

  Future<void> _fixHeader() async {
    final pos = await _raf.position();
    await _raf.setPosition(0);
    await _raf.writeFrom(_header(_dataBytes));
    await _raf.setPosition(pos);
    await _raf.flush();
  }

  Future<void> close() async {
    await _fixHeader();
    await _raf.close();
  }

  static Uint8List _header(int dataBytes) {
    final b = ByteData(44);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little); // PCM
    b.setUint16(22, 1, Endian.little); // mono
    b.setUint32(24, sampleRate, Endian.little);
    b.setUint32(28, sampleRate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataBytes, Endian.little);
    return b.buffer.asUint8List();
  }
}

/// The samples of a 16 kHz mono PCM16 .wav written by [WavWriter], as
/// floats in -1..1. The data size is taken from the file length, so a file
/// whose header was not updated before a crash is still read whole.
Float32List readWavSamples(String path) {
  final bytes = File(path).readAsBytesSync();
  if (bytes.length <= 44) return Float32List(0);
  final data = ByteData.sublistView(bytes, 44);
  final n = data.lengthInBytes ~/ 2;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Duration in seconds of a .wav written by [WavWriter], from its length.
double wavSeconds(String path) {
  final len = File(path).lengthSync();
  return len <= 44 ? 0 : (len - 44) / 2 / sampleRate;
}

/// Raw PCM16 bytes for samples, as the phone's recogniser takes them.
Uint8List toPcm16(Float32List samples) {
  final b = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i] * 32767).round().clamp(-32768, 32767);
    b.setInt16(i * 2, v, Endian.little);
  }
  return b.buffer.asUint8List();
}
