import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/system_audio.dart';

Uint8List pcm(List<int> samples) {
  final b = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    b.setInt16(i * 2, samples[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

List<int> samples(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  return [
    for (var i = 0; i + 1 < bytes.length; i += 2) d.getInt16(i, Endian.little),
  ];
}

void main() {
  test('parses the sound source setting', () {
    expect(SoundSource.parse('system'), SoundSource.system);
    expect(SoundSource.parse('nonsense'), SoundSource.mic);
    expect(SoundSource.both.usesMic && SoundSource.both.usesSystem, isTrue);
    expect(SoundSource.system.usesMic, isFalse);
  });

  test('mixes device sound into the microphone and clips', () {
    final m = PcmMixer()..addSystem(pcm([100, 30000, -30000]));
    expect(samples(m.mixMic(pcm([1, 10000, -10000]))), [101, 32767, -32768]);
  });

  test('pads with silence when no device sound came', () {
    final m = PcmMixer()..addSystem(pcm([5]));
    expect(samples(m.mixMic(pcm([1, 2, 3]))), [6, 2, 3]);
    expect(samples(m.tick(4)), [0, 0]);
  });

  test('keeps device sound across chunks in order', () {
    final m = PcmMixer()
      ..addSystem(pcm([1, 2]))
      ..addSystem(pcm([3, 4, 5]));
    expect(samples(m.tick(6)), [1, 2, 3]);
    expect(samples(m.tick(6)), [4, 5, 0]);
  });

  test('drops old device sound when it piles up', () {
    final m = PcmMixer(maxLagBytes: 4);
    for (var i = 0; i < 10; i++) {
      m.addSystem(pcm([i]));
    }
    expect(m.queued, lessThanOrEqualTo(8));
    // Newest sound is kept.
    expect(samples(m.tick(m.queued)).last, 9);
  });

  test('measures the device sound it mixes', () {
    final m = PcmMixer();
    m.mixMic(pcm([1000, 1000]));
    expect(m.systemDb, -160);
    m.addSystem(pcm([16384, 0]));
    m.mixMic(pcm([0, 0]));
    expect(m.systemDb, closeTo(-6, 0.1));
  });
}
