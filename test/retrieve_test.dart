import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/ask.dart';
import 'package:meetnote/services/retrieve.dart';

Meeting _m(String id, List<String> lines) =>
    Meeting(
        id: id,
        title: 'Họp $id',
        createdAt: DateTime(2026, 11, 1),
        audioFile: 'a.m4a',
        analysis: {'summary': 'Họp $id'},
      )
      ..segments = [
        for (final (i, t) in lines.indexed)
          Segment(speaker: 'A', text: t, start: i * 10.0, end: i * 10.0 + 9),
      ];

void main() {
  test('Vietnamese words match without accents, Japanese by pairs', () {
    expect(searchTerms('Ngân sách Q3'), ['ngan', 'sach', 'q3']);
    expect(searchTerms('予算会議'), ['予算', '算会', '会議']);
  });

  test('the passage about the question comes first', () {
    final a = _m('a', [
      'Chào mọi người',
      ...List.filled(10, 'Nói chuyện thời tiết hôm nay'),
      'Ngân sách quảng cáo quý ba là 200 triệu',
    ]);
    final b = _m('b', ['予算は来月決めます', 'よろしくお願いします']);
    final r = retrieve('ngan sach quang cao', [a, b]);
    expect(r.first.meeting, a);
    expect(r.first.text, contains('200 triệu'));
    expect(r.first.first, greaterThan(8));
    final ja = retrieve('予算はいつ決めますか', [a, b]);
    expect(ja.first.meeting, b);
    expect(retrieve('là và của', [a, b]), isEmpty);
  });

  test('asking adds the matching excerpts after the reports', () {
    final a = _m('a', ['Ngân sách quảng cáo là 200 triệu']);
    final ctx = askContext([a], question: 'Ngân sách quảng cáo bao nhiêu?');
    expect(ctx.text, contains('Transcript excerpts:'));
    expect(ctx.text, contains('[M1 lines 1-1]'));
    expect(ctx.text, contains('200 triệu'));
    expect(askContext([a]).text, isNot(contains('Transcript excerpts')));
  });
}
