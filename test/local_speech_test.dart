import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/wav_writer.dart';

const _parakeet = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8';
const _senseVoice = 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17';
const _parakeetJa = 'sherpa-onnx-nemo-parakeet-tdt_ctc-0.6b-ja-35000-int8';
const _dolphin = 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02';
const _nano = 'sherpa-onnx-cohere-transcribe-2.0-nano-int8';
const _vietnamese = 'sherpa-onnx-zipformer-vi-int8-2025-04-20';

void main() {
  setUp(() => LocalPacks.ramMb = 7500);

  test('every meeting language, auto included, has an on-device pack', () {
    for (final code in [...meetingCodes, 'auto']) {
      expect(localPackFor(code), isNotNull, reason: code);
    }
    expect(localPackFor('vi')!.kind, LocalModelKind.transducer);
    expect(localPackFor('ja')!.id, _parakeetJa);
    expect(localPackFor('ko')!.id, _senseVoice);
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
    expect(localPackFor('ja')!.id, _senseVoice);
    // Installed anyway: used.
    expect(localPackFor('fr', {_parakeet})!.id, _parakeet);
    expect(expertPacksFor('vi+ja'), isEmpty);
    // Enough for three models, not with the biggest Japanese one.
    LocalPacks.ramMb = 5500;
    expect(localPackFor('ja')!.id, _senseVoice);
    expect(expertPacksFor('vi+ja')[SpokenScript.eastAsian]!.id, _senseVoice);
    // The system does not say (Windows): taken for enough.
    LocalPacks.ramMb = null;
    expect(localPackFor('fr')!.id, _parakeet);
  });

  test('each side of a mix Dolphin hears has its specialist', () {
    Map<SpokenScript, String> ids(String lang) =>
        expertPacksFor(lang).map((k, p) => MapEntry(k, p.id));
    expect(ids('vi+ja'), {
      SpokenScript.latin: _vietnamese,
      SpokenScript.eastAsian: _parakeetJa,
    });
    // Until the better pack is there, the installed one goes on hearing it.
    expect(
      expertPacksFor('vi+ja', {
        _dolphin,
        _senseVoice,
      })[SpokenScript.eastAsian]!.id,
      _senseVoice,
    );
    expect(
      expertPacksFor('vi+ja', {
        _senseVoice,
        _parakeetJa,
      })[SpokenScript.eastAsian]!.id,
      _parakeetJa,
    );
    // Parakeet for Japanese knows no Korean.
    expect(ids('vi+ja+ko')[SpokenScript.eastAsian], _senseVoice);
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
    expect(ids('vi+ja', {_dolphin}), [_vietnamese, _parakeetJa]);
    expect(ids('vi+ja', {_dolphin, _vietnamese}), [_parakeetJa]);
    expect(ids('vi+ja', {_dolphin, _vietnamese, _senseVoice}), [_parakeetJa]);
    expect(ids('en', {_senseVoice}), [_parakeet]);
    expect(ids('en', {_senseVoice, _parakeet}), isEmpty);
    expect(ids('ja', {_senseVoice}), [_parakeetJa]);
    expect(ids('fr', {'sherpa-onnx-whisper-turbo'}), isEmpty);
  });

  test('the writing of a sentence is told apart', () {
    expect(scriptOf('Người bệnh đã tới Nigeria.'), SpokenScript.latin);
    expect(scriptOf('来週のミーティングはAWSの件です'), SpokenScript.eastAsian);
    expect(scriptOf('회의를 시작합니다'), SpokenScript.eastAsian);
    expect(scriptOf('สวัสดีครับ'), isNull);
    expect(scriptOf('123, 45'), isNull);
  });

  test('a sentence is parted where an interpreter takes over', () {
    const vi = SpokenScript.latin, ja = SpokenScript.eastAsian;
    const s = liveSampleRate;
    expect(languageTurn([(0, vi), (4 * s, vi), (9 * s, ja)], 16 * s), 9 * s);
    // An unclear piece goes with what came before.
    expect(languageTurn([(0, vi), (6 * s, null), (8 * s, ja)], 16 * s), 8 * s);
    expect(languageTurn([(0, ja), (8 * s, ja)], 16 * s), isNull);
    // Too short to trust.
    expect(languageTurn([(0, ja), (12 * s, vi)], 16 * s), isNull);
    // Laughter or a borrowed word in the middle.
    expect(languageTurn([(0, ja), (5 * s, vi), (10 * s, ja)], 16 * s), isNull);
  });

  test('pauses are found, not too close together', () {
    const s = liveSampleRate;
    final x = Float32List(8 * s);
    for (var i = 0; i < x.length; i++) {
      x[i] = i.isEven ? .1 : -.1;
    }
    void hush(double a, double b) =>
        x.fillRange((a * s).round(), (b * s).round(), .001);
    hush(3, 3.4);
    hush(3.8, 4.2); // under 1.5 s after the last one
    hush(5.5, 5.55); // too short for a pause
    hush(7.6, 8); // too near the end
    final cuts = quietPoints(x);
    expect(cuts, hasLength(1));
    expect(cuts.single / s, closeTo(3.2, .05));
    expect(quietPoints(Float32List(0)), isEmpty);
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

  group('Cohere Transcribe 2 Nano', () {
    setUp(() => LocalPacks.onWindows = true);
    tearDown(() => LocalPacks.onWindows = false);

    test('is offered on Windows only and never suggested', () {
      expect(offeredPacks.map((p) => p.id), contains(_nano));
      for (final code in [...meetingCodes, 'vi+ja', 'vi+en', 'auto']) {
        expect(localPackFor(code)!.id, isNot(_nano), reason: code);
      }
      LocalPacks.onWindows = false;
      expect(offeredPacks.map((p) => p.id), isNot(contains(_nano)));
      expect(localPacksFor('vi').map((p) => p.id), isNot(contains(_nano)));
    });

    test('being on offer takes nothing from the other packs', () {
      for (final code in ['vi+ja', 'vi+ko', 'vi+ja+ko', 'vi+en', 'ja', 'vi']) {
        List<String> ids() => [
          localPackFor(code)!.id,
          for (final p in expertPacksFor(code).values) p.id,
          for (final p in betterPacksFor(code, {_dolphin})) p.id,
        ];
        final here = ids();
        LocalPacks.onWindows = false;
        expect(here, ids(), reason: code);
        LocalPacks.onWindows = true;
      }
      expect(expertPacksFor('vi+ja'), hasLength(2));
    });

    test('goes before the other packs once installed', () {
      final all = {for (final p in localPacks) p.id};
      for (final code in ['vi', 'ja', 'en', 'vi+ja', 'vi+en', 'vi+ja+en']) {
        expect(localPackFor(code, all)!.id, _nano, reason: code);
        expect(betterPacksFor(code, {_nano}), isEmpty, reason: code);
      }
      // Languages it does not know stay with the packs that do.
      expect(localPackFor('th', all)!.kind, LocalModelKind.dolphin);
      expect(localPackFor('vi+th', all)!.kind, LocalModelKind.dolphin);
      expect(localPackFor('auto', all)!.kind, LocalModelKind.whisper);
      // Deleted again: back to what was there.
      expect(localPackFor('vi+en', all.difference({_nano}))!.id, _vietnamese);
    });

    test('on a strong phone it comes on top of the packs used live', () {
      LocalPacks.onWindows = false;
      LocalPacks.strongPhone = true;
      addTearDown(() => LocalPacks.strongPhone = false);
      final nano = offeredPacks.firstWhere((p) => p.id == _nano);
      expect(afterwardsOnly(nano), isTrue);
      // Installed or not, the meeting itself needs its light pack.
      expect(localPackFor('vi', {_nano})!.id, _vietnamese);
      expect(localPackFor('vi+ja', {_nano, _dolphin})!.id, _dolphin);
      expect(betterPacksFor('vi+ja', {_nano, _dolphin}), isNotEmpty);
      LocalPacks.onWindows = true;
      expect(afterwardsOnly(nano), isFalse);
    });

    test('short lines it doubts are left out, longer ones kept', () {
      expect(madeUp(.4, 1.5), isTrue);
      expect(madeUp(.4, 8), isFalse);
      expect(madeUp(.6, 1.5), isFalse);
    });

    test('capitals stay in a sentence without other Latin letters', () {
      expect(cleanLocalText('AI蓬莱の研究所', allCaps: false), 'AI蓬莱の研究所');
    });

    test('two languages in one sentence are told from a borrowed word', () {
      expect(inTwoScripts('dạ vâng ạ はいありがとうございます'), isTrue);
      expect(inTwoScripts('LMSについて話したいと思います'), isFalse);
      expect(inTwoScripts('Về phần này thì tôi xin nói'), isFalse);
    });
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
            LocalModelKind.nemoCtc ||
            LocalModelKind.dolphin ||
            LocalModelKind.omnilingual:
          expect(p.files.keys, contains('model'));
        case LocalModelKind.whisper || LocalModelKind.cohereNano:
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
