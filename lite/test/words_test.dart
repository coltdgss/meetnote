import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/bpe_vocab.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/packs.dart';
import 'package:meetnote_lite/recorder.dart';
import 'package:meetnote_lite/transcriber.dart';
import 'package:meetnote_lite/words.dart';
import 'package:record/record.dart';

void main() {
  group('applyWords', () {
    final w = WordList(
      words: ['Tokutei', 'Ikusei Shuro', 'Tanaka'],
      fixes: [
        const WordFix('to ku tei', 'Tokutei'),
        const WordFix('iku sei', 'Ikusei'),
        const WordFix('tokuteigino', '特定技能'),
      ],
    );

    test('restores the user\'s spelling, whole words only', () {
      expect(applyWords('visa tokutei và ikusei shuro', w),
          'visa Tokutei và Ikusei Shuro');
      // Part of a longer word is left alone.
      expect(applyWords('tokuteiX', w), 'tokuteiX');
      expect(applyWords('anh TANAKA nói', w), 'anh Tanaka nói');
    });

    test('fixes run before the words, longest first', () {
      expect(applyWords('diện to ku tei số 1', w), 'diện Tokutei số 1');
      expect(applyWords('tokuteigino', w), '特定技能');
    });

    test('Japanese is matched without word boundaries', () {
      final j = WordList(fixes: [const WordFix('とくてい', '特定')]);
      expect(applyWords('これはとくていぎのうです', j), 'これは特定ぎのうです');
    });

    test('Vietnamese letters count as part of a word', () {
      final v = WordList(fixes: [const WordFix('an', 'ăn')]);
      expect(applyWords('bạn an cơm, ăn rồi', v), 'bạn ăn cơm, ăn rồi');
      expect(applyWords('ancơm', v), 'ancơm');
    });

    test('an empty fix target removes the word', () {
      final v = WordList(fixes: [const WordFix('ờ', '')]);
      expect(applyWords('thì ờ chúng ta', v), 'thì  chúng ta');
    });
  });

  test('terms join words and fix targets without repeats', () {
    final w = WordList(
      words: ['Tokutei', 'tokutei', ' '],
      fixes: [const WordFix('a', 'Tokutei'), const WordFix('b', 'Tanaka')],
    );
    expect(w.terms, ['Tokutei', 'Tanaka']);
  });

  test('lists survive saving and a broken store reads as empty', () {
    final all = {
      '': WordList(words: ['Tokutei'], fixes: [const WordFix('x', 'y')]),
      'GSS': WordList(words: ['Ikusei Shuro']),
      'empty': WordList(),
    };
    final back = Words.decode(Words.encode(all));
    expect(back.keys, ['', 'GSS']);
    expect(back['']!.fixes.single.to, 'y');
    expect(back['GSS']!.words, ['Ikusei Shuro']);
    expect(Words.decode('{oops'), isEmpty);
    expect(WordList(words: ['a']).merge(WordList(words: ['b'])).words, ['a', 'b']);
  });

  test('applying words keeps the original lines untouched', () {
    final segs = [
      Segment(start: 0, end: 1, text: 'tokutei', speaker: 1, lang: 'vi'),
      Segment(start: 1, end: 2, text: 'xin chào'),
    ];
    final (out, n) = applyWordsTo(segs, WordList(words: ['Tokutei']));
    expect(n, 1);
    expect(out[0].text, 'Tokutei');
    expect(out[0].speaker, 1);
    expect(out[0].lang, 'vi');
    expect(segs[0].text, 'tokutei');
  });

  test('capFirst gives the Vietnamese pack normal capitals', () {
    expect(capFirst('XIN CHÀO CÁC BẠN'.toLowerCase()), 'Xin chào các bạn');
    expect(capFirst('  đúng'), 'Đúng');
    expect(capFirst(''), '');
  });

  test('hotword lines for each engine', () {
    expect(viHotwords(['Tokutei', 'a:b', '  ']), 'TOKUTEI\nA B');
    final long = List.generate(60, (i) => 'word$i');
    final q = qwenHotwords(['Ikusei, Shuro', ...long]);
    expect(q.startsWith('Ikusei  Shuro,word0'), isTrue);
    expect(q.length, lessThanOrEqualTo(201));
  });

  group('AudioCheck', () {
    test('a pause between speakers is not "quiet"', () {
      final c = AudioCheck();
      expect(c.add(0.05, 0, 1), AudioQuality.ok);
      for (var i = 0; i < 6; i++) {
        expect(c.add(0.002, 0, 1), AudioQuality.ok);
      }
    });

    test('long faint sound is "quiet" until speech returns', () {
      final c = AudioCheck();
      var q = AudioQuality.ok;
      for (var i = 0; i < 10; i++) {
        q = c.add(0.004, 0, 1);
      }
      expect(q, AudioQuality.quiet);
      expect(c.add(0.05, 0, 0.1), AudioQuality.ok);
    });

    test('clipping shows for a few seconds', () {
      final c = AudioCheck();
      expect(c.add(0.3, 0.01, 0.1), AudioQuality.clipping);
      expect(c.add(0.05, 0, 1), AudioQuality.clipping);
      expect(c.add(0.05, 0, 3), AudioQuality.ok);
    });
  });

  test('an external mic is preferred: wired, then Bluetooth', () {
    const phone = InputDevice(id: '1', label: 'Phone', type: InputDeviceType.builtIn);
    const bt = InputDevice(id: '2', label: 'Buds', type: InputDeviceType.bluetoothSco);
    const wired = InputDevice(id: '3', label: 'Lav', type: InputDeviceType.wiredHeadset);
    expect(pickExternalMic([phone]), isNull);
    expect(pickExternalMic([phone, bt]), bt);
    expect(pickExternalMic([bt, phone, wired]), wired);
  });

  test('pack versions come from the file name', () {
    expect(packVi.version, '2025-04-20');
    expect(packSpeaker.version, '');
  });

  test('SentencePiece pieces are read from the model file', () {
    Uint8List piece(String s, double score) {
      final text = utf8.encode(s);
      final f = ByteData(4)..setFloat32(0, score, Endian.little);
      return Uint8List.fromList([
        0x0a, text.length, ...text, // 1: piece
        0x15, ...f.buffer.asUint8List(), // 2: score
        0x18, 0x01, // 3: type
      ]);
    }

    final a = piece('<unk>', 0);
    final b = piece('▁MỘT', -4.25);
    final spec = utf8.encode('trainer');
    final bytes = Uint8List.fromList([
      0x0a, a.length, ...a,
      0x0a, b.length, ...b,
      0x12, spec.length, ...spec, // 2: trainer spec, skipped
      0x1a, 0x81, 0x01, ...List.filled(129, 0), // 3: two-byte length
    ]);
    final p = sentencePieces(bytes);
    expect(p.length, 2);
    expect(p[1].$1, '▁MỘT');
    expect(p[1].$2, closeTo(-4.25, 1e-6));
  });

  test('every recording tip has its words in each language', () {
    for (final lang in ['vi', 'en', 'ja']) {
      final m = jsonDecode(File('assets/i18n/$lang.json').readAsStringSync()) as Map;
      for (final k in ['near', 'mic', 'quiet', 'one', 'words']) {
        expect(m.containsKey('record.tip_$k'), isTrue, reason: '$lang $k');
      }
    }
  });

  test('each engine says what it does with the word list', () {
    for (final e in Engine.values) {
      expect(wordSupport(e), isNotEmpty);
    }
  });
}
