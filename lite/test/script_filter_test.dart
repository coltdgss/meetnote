import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/script_filter.dart';

void main() {
  group('dropForeignScripts', () {
    test('takes Hindi, Russian, Korean and Thai out of Japanese', () {
      expect(dropForeignScripts('हाँ 資覚', 'ja'), '資覚');
      expect(dropForeignScripts('Очник リから', 'ja'), 'リから');
      expect(dropForeignScripts('今日は 안녕 会議です', 'ja'), '今日は 会議です');
      expect(dropForeignScripts('これは สวัสดี です。', 'ja'), 'これは です。');
      expect(dropForeignScripts('यार से प्रॉ', 'ja'), '');
      expect(foreignLetters('हाँ 資覚 ну', 'ja'), 5);
    });

    test('keeps Latin names, digits, punctuation and long vowels', () {
      expect(dropForeignScripts('EMOの資料、3ページ目です。', 'ja'), 'EMOの資料、3ページ目です。');
      expect(
        dropForeignScripts('Sangatan速度は100%です', 'ja'),
        'Sangatan速度は100%です',
      );
      expect(dropForeignScripts('ＯＫ、ｗｉｆｉ　ですー', 'ja'), 'ＯＫ、ｗｉｆｉ　ですー');
      expect(foreignLetters('Tanakaさん 東京', 'ja'), 0);
    });

    test('Chinese goes when it has a character Japanese never writes', () {
      expect(dropForeignScripts('但是现在 ну', 'ja'), '');
      expect(dropForeignScripts('监控 ヤスミスはツアー', 'ja'), 'ヤスミスはツアー');
      expect(dropForeignScripts('记录後に', 'ja'), 'に');
      expect(foreignLetters('所以我旁边。', 'ja'), 5);
      // Chinese written only with characters Japanese shares can't be told
      // apart, and real kanji, old forms and name kanji all stay.
      expect(dropForeignScripts('好啦 会議', 'ja'), '好啦 会議');
      expect(dropForeignScripts('髙橋さんと山﨑さん、葛飾区の辻々', 'ja'), '髙橋さんと山﨑さん、葛飾区の辻々');
      expect(foreignLetters('危機管理室によると全国的に被害を報告', 'ja'), 0);
    });

    test('other languages are left alone', () {
      expect(dropForeignScripts('Xin chào Очник', 'vi'), 'Xin chào Очник');
      expect(dropForeignScripts('नमस्ते', 'hi'), 'नमस्ते');
      expect(filtersScripts('ja'), isTrue);
      expect(filtersScripts('vi'), isFalse);
    });
  });

  test('per line, in each line\'s own language; empty lines go', () {
    final m = Meeting(
      id: 'm',
      folder: '/x',
      name: 'T',
      created: DateTime(2026),
      language: 'vi',
      langSwitches: [LangSwitch(10, 'ja')],
    );
    final segs = [
      Segment(start: 0, end: 5, text: 'Chào Очник', speaker: 0),
      Segment(start: 11, end: 14, text: 'हाँ', speaker: 0),
      Segment(start: 15, end: 18, text: 'リから ну', speaker: 1),
    ];
    final out = dropForeignScriptsIn(m, segs);
    expect(out.map((s) => s.text), ['Chào Очник', 'リから']);
    expect(out.last.speaker, 1);
    // The lines passed in are unchanged.
    expect(segs.last.text, 'リから ну');
  });
}
