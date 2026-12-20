import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';

void main() {
  test('every meeting language, auto included, has an on-device pack', () {
    for (final code in [...meetingCodes, 'auto']) {
      expect(localPackFor(code), isNotNull, reason: code);
    }
    expect(localPackFor('vi')!.kind, LocalModelKind.transducer);
    expect(localPackFor('ja')!.kind, LocalModelKind.senseVoice);
    expect(localPackFor('auto')!.id, 'sherpa-onnx-whisper-base');
    // Suggestions are light packs; a heavy one is used once installed.
    expect(localPackFor('de')!.heavy, isFalse);
    expect(
      localPackFor('de', {'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8'})!.kind,
      LocalModelKind.nemoTransducer,
    );
    expect(
      localPackFor('vi', {'sherpa-onnx-whisper-turbo'})!.id,
      'sherpa-onnx-whisper-turbo',
    );
  });

  test('meeting-only languages get a fitting light pack', () {
    expect(localPackFor('th')!.kind, LocalModelKind.dolphin);
    expect(localPackFor('fr')!.id, 'sherpa-onnx-whisper-base');
    expect(
      localPackFor('fr', {'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8'})!.kind,
      LocalModelKind.nemoTransducer,
    );
    expect(localPackFor('th+en')!.id, 'sherpa-onnx-whisper-base');
  });

  test('a mix goes to a pack that knows all its languages', () {
    expect(localPackFor('vi+ja')!.kind, LocalModelKind.dolphin);
    expect(localPackFor('ja+en')!.kind, LocalModelKind.senseVoice);
    expect(localPackFor('vi+de')!.id, 'sherpa-onnx-whisper-base');
    // The Vietnamese-only pack never takes a mix.
    expect(
      localPacksFor('vi+ja').map((p) => p.kind),
      isNot(contains(LocalModelKind.transducer)),
    );
  });

  test('every region has packs, and each pack says who it is for', () {
    for (final g in PackGroup.values) {
      expect(localPacks.any((p) => p.group == g), isTrue, reason: g.name);
    }
    expect(localPacks.map((p) => p.id).toSet().length, localPacks.length);
  });

  test('pack files are the ones the recogniser needs', () {
    for (final p in localPacks) {
      expect(p.files['tokens'], isNotNull, reason: p.id);
      switch (p.kind) {
        case LocalModelKind.transducer || LocalModelKind.nemoTransducer:
          expect(p.files.keys, containsAll(['encoder', 'decoder', 'joiner']));
        case LocalModelKind.senseVoice ||
            LocalModelKind.dolphin ||
            LocalModelKind.omnilingual:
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
