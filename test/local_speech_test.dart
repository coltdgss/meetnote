import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';

const _parakeet = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8';
const _senseVoice = 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17';
const _dolphin = 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02';
const _vietnamese = 'sherpa-onnx-zipformer-vi-int8-2025-04-20';

void main() {
  setUp(() => LocalPacks.ramMb = 7500);

  test('every meeting language, auto included, has an on-device pack', () {
    for (final code in [...meetingCodes, 'auto']) {
      expect(localPackFor(code), isNotNull, reason: code);
    }
    expect(localPackFor('vi')!.kind, LocalModelKind.transducer);
    expect(localPackFor('ja')!.kind, LocalModelKind.senseVoice);
    expect(localPackFor('auto')!.id, 'sherpa-onnx-whisper-base');
    expect(localPackFor('de')!.id, _parakeet);
    expect(localPackFor('en')!.id, _parakeet);
    expect(
      localPackFor('vi', {'sherpa-onnx-whisper-turbo'})!.id,
      'sherpa-onnx-whisper-turbo',
    );
  });

  test('meeting-only languages get a fitting light pack', () {
    expect(localPackFor('th')!.kind, LocalModelKind.dolphin);
    expect(localPackFor('fr')!.id, _parakeet);
    expect(localPackFor('th+en')!.id, 'sherpa-onnx-whisper-base');
  });

  test('a device short of memory gets lighter packs', () {
    LocalPacks.ramMb = 3800;
    expect(localPackFor('fr')!.id, 'sherpa-onnx-whisper-base');
    expect(localPackFor('en')!.id, _senseVoice);
    // Installed anyway: used.
    expect(localPackFor('fr', {_parakeet})!.id, _parakeet);
    expect(expertPacksFor('vi+ja'), isEmpty);
    // The system does not say (Windows): taken for enough.
    LocalPacks.ramMb = null;
    expect(localPackFor('fr')!.id, _parakeet);
  });

  test('each side of a mix Dolphin hears has its specialist', () {
    Map<SpokenScript, String> ids(String lang) =>
        expertPacksFor(lang).map((k, p) => MapEntry(k, p.id));
    expect(ids('vi+ja'), {
      SpokenScript.latin: _vietnamese,
      SpokenScript.eastAsian: _senseVoice,
    });
    expect(ids('vi+th'), {SpokenScript.latin: _vietnamese});
    // Same letters: the writing does not tell them apart.
    expect(ids('vi+id'), isEmpty);
    expect(ids('ja+en'), isEmpty);
    expect(ids('vi+en'), isEmpty);
    expect(ids('vi'), isEmpty);
  });

  test('better packs are fetched only where a weaker one stands in', () {
    List<String> ids(String lang, Set<String> installed) => [
      for (final p in betterPacksFor(lang, installed)) p.id,
    ];
    expect(ids('vi+ja', {}), isEmpty);
    expect(ids('vi+ja', {_dolphin}), [_vietnamese, _senseVoice]);
    expect(ids('vi+ja', {_dolphin, _vietnamese}), [_senseVoice]);
    expect(ids('en', {_senseVoice}), [_parakeet]);
    expect(ids('en', {_senseVoice, _parakeet}), isEmpty);
    expect(ids('ja', {_senseVoice}), isEmpty);
    expect(ids('fr', {'sherpa-onnx-whisper-turbo'}), isEmpty);
  });

  test('the writing of a sentence is told apart', () {
    expect(scriptOf('Người bệnh đã tới Nigeria.'), SpokenScript.latin);
    expect(scriptOf('来週のミーティングはAWSの件です'), SpokenScript.eastAsian);
    expect(scriptOf('회의를 시작합니다'), SpokenScript.eastAsian);
    expect(scriptOf('สวัสดีครับ'), isNull);
    expect(scriptOf('123, 45'), isNull);
  });

  test('terms the Vietnamese pack cannot spell are left out', () {
    final tokens = {...'ABCDEGHIKLMNOPRSTUVXY'.split(''), 'Đ', 'À', '▁'};
    expect(termsToHear(['Đà  Lạt', 'Đà  Nam', '田中', ' ', 'nam'], tokens), [
      'ĐÀ NAM',
      'NAM',
    ]);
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
