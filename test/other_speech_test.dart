import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/services/vietnamese.dart';

const _vi = 'à thì bọn em cũng đang làm phần từ vựng với lại ngữ pháp rồi ạ';
// Japanese and English as the Vietnamese pack writes them.
const _ja = 'malas gay ta xi mas ê tô mát nê tô ni hông ni ta tô kiêu đô';
const _en = 'wil ostal hevern like smart insion dam seacher wormy hard ok';

Meeting _meeting(String lang, List<String> windows) => Meeting(
  id: 'm',
  title: 'x',
  createdAt: DateTime(2026, 12, 24),
  audioFile: 'audio.wav',
  meetingLang: lang,
  segments: [
    for (final (i, x) in windows.indexed)
      Segment(speaker: 'A', text: x, start: i * 120.0, end: i * 120.0 + 9),
  ],
);

void main() {
  test('Vietnamese syllables are told from others', () {
    for (final w in 'nghiêng giếng gì quyết khuỷu học lúc ừ yêu thuở quốc '
            'Nguyễn đường xoong ăn quý'
        .split(' ')) {
      expect(isVietnameseSyllable(w), isTrue, reason: w);
    }
    for (final w in 'malas smart hevern oxy online data'.split(' ')) {
      expect(isVietnameseSyllable(w), isFalse, reason: w);
    }
  });

  test('speech in another language is noticed, borrowed words are not', () {
    expect(otherSpeech(_meeting('vi', [_vi, _ja, _en, _vi]), 'vi'), [120, 240]);
    expect(otherSpeech(_meeting('vi+ja', [_vi, _en, _en]), 'vi'), [120, 240]);
    const terms = '$_vi $_vi file slide lms';
    expect(otherSpeech(_meeting('vi', [terms, terms, terms]), 'vi'), isEmpty);
    // One stretch may be a song or noise.
    expect(otherSpeech(_meeting('vi', [_vi, _ja, _vi]), 'vi'), isEmpty);
    // Cannot be told: English is expected, or Vietnamese is not.
    expect(otherSpeech(_meeting('vi+en', [_en, _en]), 'vi'), isEmpty);
    expect(otherSpeech(_meeting('en', [_en, _en]), 'vi'), isEmpty);
    expect(otherSpeech(_meeting('auto', [_en, _en]), 'vi'), isEmpty);
    // Japanese writing is not Vietnamese gone wrong.
    const written = 'よろしくお願いいたします 日本語で話します';
    expect(otherSpeech(_meeting('vi+ja', [written, written]), 'vi'), isEmpty);
  });

  test('the Vietnamese pack is trusted only with Vietnamese', () {
    expect(soundsVietnamese(_vi, 5), isTrue);
    expect(soundsVietnamese(_en, 8), isFalse);
    expect(soundsVietnamese('ờ nói chung là', 15), isFalse);
    expect(soundsVietnamese('', 3), isFalse);
  });

  test('Vietnamese with English goes to two packs, once both are there', () {
    final ram = LocalPacks.ramMb;
    addTearDown(() => LocalPacks.ramMb = ram);
    LocalPacks.ramMb = null;
    final ids = [for (final p in pairFor('vi+ja+en')) p.id];
    expect(ids, hasLength(2));
    expect(pairFor('vi+en').map((p) => p.id), ids);
    expect(pairFor('vi+ja'), isEmpty);
    expect(pairFor('vi+en+fr'), isEmpty);
    expect(localPackFor('vi+en', ids.toSet())!.id, ids.first);
    expect(localPackFor('vi+en', {ids.first})!.id, isNot(ids.first));
    const base = 'sherpa-onnx-whisper-base';
    expect(betterPacksFor('vi+en', {base}).map((p) => p.id), ids);
    expect(betterPacksFor('vi+en', {base, ...ids}), isEmpty);
    LocalPacks.ramMb = 3800;
    expect(pairFor('vi+en'), isEmpty);
  });

  test('speech without a pause is cut where it is quietest', () {
    final x = Float32List(40 * 16000)..fillRange(0, 40 * 16000, .5);
    x.fillRange(18 * 16000, 18 * 16000 + 3200, .1);
    // Quieter still, but too close to the end to share the work.
    x.fillRange(38 * 16000, 38 * 16000 + 3200, 0);
    expect(quietestMiddle(x) / 16000, closeTo(18.1, .1));
  });

  test('numbers said in words count as said', () {
    expect(vietnameseNumbers('đủ hai mươi lăm bài'), contains('25'));
    expect(vietnameseNumbers('mười lăm tiết, mười phút'), containsAll(['15', '10']));
    expect(vietnameseNumbers('hơn một trăm mê'), contains('100'));
    expect(vietnameseNumbers('một trăm linh năm'), contains('105'));
    expect(
      vietnameseNumbers('hai nghìn không trăm hai mươi sáu'),
      contains('2026'),
    );
    expect(vietnameseNumbers('ba mươi chín nghìn'), containsAll(['39', '39000']));
    expect(vietnameseNumbers('một triệu rưỡi'), contains('1500000'));
    expect(vietnameseNumbers('có ba người'), isEmpty);
    final said = transcriptNumbers([
      Segment(speaker: 'A', text: 'đủ hai mươi lăm bài', start: 0, end: 2),
    ]);
    expect(unseenNumbers('25 bài, 40 phút', said), ['40']);
  });
}
