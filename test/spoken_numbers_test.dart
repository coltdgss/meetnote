import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/spoken_numbers.dart';
import 'package:meetnote/services/verify.dart';

void main() {
  const cases = {
    'one thousand and twenty candles': ['1020'],
    'twelve hundred, not nine hundred and sixty': ['1200', '960'],
    'seventy-six thousand five hundred pounds': ['76500'],
    'about a hundred and forty thousand records': ['140000'],
    'the twenty-second of March': ['22'],
    'nineteen or twenty': ['19', '20'],
    'one hundred and two hundred': ['100', '200'],
    'twenty, forty, forty': ['20', '40'],
    'in twenty twenty-seven': ['2027'],
    'four point five percent': ['45'],
    'two million three hundred thousand': ['2300000'],
    'một nghìn không trăm hai mươi cây': ['1020'],
    'hai mươi lăm triệu năm trăm nghìn': ['25500000'],
    'ngày mười bốn': ['14'],
    'ba trăm linh năm': ['305'],
    '二千個、二十二日': ['2000', '22'],
    '〇・八パーセント': ['08'],
    '二〇二七年十二月': ['2027', '12'],
    '一万五千円と三億': ['15000', '300000000'],
  };
  for (final c in cases.entries) {
    test(c.key, () => expect(spokenNumbers(c.key), containsAll(c.value)));
  }

  test('text without numbers gives none', () {
    expect(spokenNumbers('The team and the plan, point taken.'), isEmpty);
  });

  test('a figure said in words is not flagged, an invented one still is', () {
    final said = transcriptNumbers([
      Segment(
        speaker: 'A',
        text: 'We have one thousand and twenty candles.',
        start: 0,
        end: 3,
      ),
    ]);
    expect(unseenNumbers('Còn 1.020 cây nến', said), isEmpty);
    expect(unseenNumbers('Còn 1.200 cây nến', said), ['1200']);
    expect(unseenNumbers('Đính chính ở [#18]', said), isEmpty);
  });
}
