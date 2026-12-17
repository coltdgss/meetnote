import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';

void main() {
  test('every meeting language, auto included, has an on-device pack', () {
    for (final code in [...languageCodes, 'auto']) {
      expect(localPackFor(code), isNotNull, reason: code);
    }
    expect(localPackFor('vi')!.kind, LocalModelKind.transducer);
    expect(localPackFor('ja')!.kind, LocalModelKind.senseVoice);
    expect(localPackFor('auto')!.kind, LocalModelKind.whisper);
  });

  test('pack files are the ones the recogniser needs', () {
    for (final p in localPacks) {
      expect(p.files['tokens'], isNotNull, reason: p.id);
      switch (p.kind) {
        case LocalModelKind.transducer:
          expect(p.files.keys, containsAll(['encoder', 'decoder', 'joiner']));
        case LocalModelKind.senseVoice:
          expect(p.files.keys, contains('model'));
        case LocalModelKind.whisper:
          expect(p.files.keys, containsAll(['encoder', 'decoder']));
      }
      expect(p.url, endsWith('${p.id}.tar.bz2'));
    }
  });

  test('recogniser text is tidied', () {
    expect(cleanLocalText('  RỒI CŨNG  HỖ TRỢ '), 'Rồi cũng hỗ trợ');
    expect(cleanLocalText('Hello there.'), 'Hello there.');
    expect(cleanLocalText('うちの中学は'), 'うちの中学は');
    expect(cleanLocalText(' . , '), '');
  });

  test('PCM bytes become samples', () {
    final pcm = Uint8List.fromList([0, 0, 0xff, 0x7f, 0x00, 0x80]);
    final x = pcmToFloat(pcm);
    expect(x[0], 0);
    expect(x[1], closeTo(1, 1e-4));
    expect(x[2], -1);
  });

  test('on device is free, and speakers are told apart afterwards', () {
    expect(liveProviders, contains('local'));
    expect(livePerHour('local'), 0);
    expect(liveHasSpeakers('local'), isFalse);
  });
}
