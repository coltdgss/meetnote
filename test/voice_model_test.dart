// Runs the real speaker model on real recordings. Needs the model and the
// sr-data clips on disk, so it only runs when MEETNOTE_VOICE_DATA points at
// a folder holding campplus.onnx and the *.wav files from
// https://github.com/csukuangfj/sr-data (enroll/ and test/).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/voice_engine.dart';
import 'package:meetnote/services/voice_match.dart';

void main() {
  final dir = Platform.environment['MEETNOTE_VOICE_DATA'];
  test('enrolled voices match the same people in new recordings', () {
    List<double> emb(String f) => computeEmbedding(
      '$dir/campplus.onnx',
      parseWav(File('$dir/$f').readAsBytesSync())!.samples,
    );
    final people = {
      'fangjun': [emb('fangjun-sr-1.wav'), emb('fangjun-sr-2.wav')],
      'leijun': [emb('leijun-sr-1.wav')],
      'liudehua': [emb('liudehua-sr-1.wav')],
    };
    final speakers = {
      'A': emb('leijun-test-sr-1.wav'),
      'B': emb('fangjun-test-sr-1.wav'),
      'C': emb('liudehua-test-sr-1.wav'),
    };
    for (final s in speakers.entries) {
      for (final p in people.entries) {
        // ignore: avoid_print
        print(
          '${s.key} vs ${p.key}: '
          '${cosine(s.value, meanEmbedding(p.value)).toStringAsFixed(3)}',
        );
      }
    }
    final m = matchVoices(speakers, people);
    expect(m['A']?.$1, 'leijun');
    expect(m['B']?.$1, 'fangjun');
    expect(m['C']?.$1, 'liudehua');
    // An unknown voice is left unnamed.
    final m2 = matchVoices(
      {'X': speakers['C']!},
      {'fangjun': people['fangjun']!, 'leijun': people['leijun']!},
    );
    expect(m2, isEmpty);
  }, skip: dir == null ? 'set MEETNOTE_VOICE_DATA to run' : false);
}
