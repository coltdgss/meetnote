import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/playback.dart';
import 'package:meetnote_lite/search.dart';

void main() {
  test('search ignores case and Vietnamese accents, places stay the same', () {
    expect(foldForSearch('Họp Dự Án ĐỨC'), 'hop du an duc');
    expect(foldForSearch('Họp').length, 'Họp'.length);
    expect(foldForSearch('特定技能のビザ'), '特定技能のビザ');
  });

  test('finds lines across meetings, newest meeting first', () {
    Meeting m(String id, int day) =>
        Meeting(id: id, folder: '/x/$id', name: id, created: DateTime(2026, 12, day));
    final a = m('a', 1);
    final b = m('b', 5);
    final hits = searchLines({
      a: [Segment(start: 3, end: 5, text: 'Visa Tokutei và kỹ năng')],
      b: [
        Segment(start: 1, end: 2, text: 'không có gì'),
        Segment(start: 9, end: 12, text: 'Hỏi về tokutei ginou'),
        Segment(start: 20, end: 22, text: '特定技能はtokuteiです'),
      ],
    }, 'TOKUTEI');
    expect(hits.map((h) => '${h.meeting.id}@${h.segment.start}'), ['b@9.0', 'b@20.0', 'a@3.0']);
    expect(hits.first.at, 'Hỏi về '.length);
    expect(searchLines({a: [Segment(start: 0, end: 1, text: 'kỹ năng')]}, 'ky nang').length, 1);
    expect(searchLines({a: []}, '  '), isEmpty);
  });

  test('a time in the meeting is found in the right part', () {
    expect(partAt([300, 300, 120], 10), (0, 10.0));
    expect(partAt([300, 300, 120], 310), (1, 10.0));
    expect(partAt([300, 300, 120], 9999), (2, 120.0));
    expect(partAt([], 5), isNull);
  });
}
