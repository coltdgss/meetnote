import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/live_gain.dart';
import 'package:meetnote/services/wav_writer.dart';

Uint8List tone(int amp) {
  final b = ByteData(3200);
  for (var k = 0; k < 1600; k++) {
    b.setInt16(k * 2, k.isEven ? amp : -amp, Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  test('lifts a quiet voice towards a normal level', () {
    final g = LiveGain();
    for (var i = 0; i < 30; i++) {
      g.apply(tone(10)); // room noise, about -70 dBFS
    }
    Uint8List out = Uint8List(0);
    for (var i = 0; i < 81; i++) {
      out = g.apply(i % 4 == 3 ? tone(10) : tone(130)); // about -48 dBFS
    }
    expect(g.gainDb, closeTo(LiveGain.maxGainDb, 0.5));
    expect(pcmDb(out), closeTo(-48 + LiveGain.maxGainDb, 1));
    expect(g.boosting, isTrue);
  });

  test('leaves normal speech alone and never clips', () {
    final g = LiveGain();
    for (var i = 0; i < 50; i++) {
      final input = tone(8000); // about -12 dBFS
      expect(g.apply(input), same(input));
    }
    expect(g.gainDb, 0);
    // After a quiet stretch a sudden shout is turned down at once.
    for (var i = 0; i < 30; i++) {
      g.apply(tone(10));
    }
    for (var i = 0; i < 40; i++) {
      g.apply(tone(300));
    }
    expect(g.gainDb, greaterThan(5));
    final shout = g.apply(tone(30000));
    expect(pcmDb(shout), lessThanOrEqualTo(0));
    expect(g.gainDb, 0);
  });

  test('does not pump up the hiss of a noisy room', () {
    final g = LiveGain();
    for (var i = 0; i < 100; i++) {
      g.apply(tone(300)); // steady noise, about -41 dBFS
    }
    expect(g.gainDb, lessThan(1));
  });

  test('digital silence stays silent', () {
    final g = LiveGain();
    final z = Uint8List(3200);
    expect(g.apply(z), same(z));
  });
}
