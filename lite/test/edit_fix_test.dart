import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/words.dart';

void main() {
  String? f(String a, String b) {
    final x = fixFromEdit(a, b);
    return x == null ? null : '${x.from}→${x.to}';
  }

  test('a changed word or name becomes a fix, widened to whole words', () {
    expect(f('visa toku tei số 1', 'visa Tokutei số 1'), 'toku tei→Tokutei');
    expect(f('anh tana ka nói', 'anh Tanaka nói'), 'tana ka→Tanaka');
    expect(f('gặp chị Hoa hôm qua', 'gặp chị Hòa hôm qua'), 'Hoa→Hòa');
    expect(f('tokutei', 'Tokutei'), 'tokutei→Tokutei');
  });

  test('Japanese is compared character by character', () {
    expect(f('これはとくていぎのうです', 'これは特定技能です'), 'とくていぎのう→特定技能');
  });

  test('additions, deletions and big rewrites are not offered', () {
    expect(f('họp lúc 3 giờ', 'họp lúc 3 giờ chiều'), isNull);
    expect(f('họp lúc 3 giờ chiều', 'họp lúc 3 giờ'), isNull);
    expect(f('một hai ba bốn năm sáu', 'bảy tám chín mười mười một mười hai'), isNull);
    expect(f('giống', 'giống'), isNull);
  });

  test('adding to a list: case-only goes to words, no repeats', () {
    var w = WordList();
    w = withFix(w, const WordFix('tokutei', 'Tokutei'));
    w = withFix(w, const WordFix('tokutei', 'Tokutei'));
    expect(w.words, ['Tokutei']);
    w = withFix(w, const WordFix('toku tei', 'Tokutei'));
    w = withFix(w, const WordFix('Toku Tei', 'Tokutei'));
    expect(w.fixes.length, 1);
  });
}
