import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/cohere_nano.dart';

void main() {
  test('a tone shows in the mel band of its pitch', () {
    // Faint noise throughout, a tone in the first half: the row that falls
    // most from one half to the other is the tone's.
    double band(double hz) {
      final noise = math.Random(1);
      final x = Float32List(16000);
      for (var i = 0; i < x.length; i++) {
        x[i] = .001 * (noise.nextDouble() - .5);
        if (i < 8000) x[i] += .3 * math.sin(2 * math.pi * hz * i / 16000);
      }
      final mel = nanoMel(x);
      expect(mel.length, 128 * 100);
      var top = 0.0, at = 0;
      for (var b = 0; b < 128; b++) {
        double sum(int from, int to) =>
            mel.sublist(b * 100 + from, b * 100 + to).fold(0, (a, v) => a + v);
        expect(sum(0, 100) / 100, closeTo(0, 1e-3));
        final fall = sum(5, 45) - sum(55, 95);
        if (fall > top) (top, at) = (fall, b);
      }
      return at.toDouble();
    }

    // 1000 Hz is 15 on Slaney's scale, 8000 Hz is 45.2, with 129 steps.
    expect(band(1000), closeTo(15 / 45.2 * 129 - 1, 4));
    expect(band(4000), closeTo(35.16 / 45.2 * 129 - 1, 4));
  });

  test('silence and very short sound give no broken numbers', () {
    expect(nanoMel(Float32List(16000)).every((v) => v.isFinite), isTrue);
    expect(nanoMel(Float32List(100)), isEmpty);
  });

  test('pieces become text, rare characters byte by byte', () {
    expect(nanoText(['▁Xin', '▁ch', 'ào']), 'Xin chào');
    expect(nanoText(['<|vi|>', '▁a', '<0xE9>', '<0xBE>', '<0x8D>']), 'a龍');
    expect(nanoText(const []), '');
  });
}
