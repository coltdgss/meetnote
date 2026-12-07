import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/ics.dart';

void main() {
  test('the Word file holds headings, bullets and bold names', () {
    final bytes = markdownToDocx(
      '# Họp <giá> & tiến độ\n\n## Tóm tắt\nChốt giá.\n- Gửi báo giá\n'
      '[0:05] **Lan**: Xin chào\n---\n_MeetNote_',
      title: 'Họp giá',
    );
    final zip = ZipDecoder().decodeBytes(bytes);
    final names = zip.files.map((f) => f.name).toSet();
    expect(
      names,
      containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'word/document.xml',
        'word/styles.xml',
      ]),
    );
    final doc = utf8.decode(zip.findFile('word/document.xml')!.content);
    expect(doc, contains('<w:pStyle w:val="Title"/>'));
    expect(doc, contains('Họp &lt;giá&gt; &amp; tiến độ'));
    expect(doc, contains('<w:pStyle w:val="Heading1"/>'));
    expect(doc, contains('• Gửi báo giá'));
    expect(
      doc,
      contains('<w:rPr><w:b/></w:rPr><w:t xml:space="preserve">Lan</w:t>'),
    );
    expect(doc, contains('<w:i/>'));
    expect(doc, isNot(contains('**')));
  });

  group('due dates', () {
    final at = DateTime(2026, 12, 7);
    test('full dates in common forms', () {
      expect(parseDue('2026-12-15', after: at), DateTime(2026, 12, 15));
      expect(parseDue('hạn 15/12/2026', after: at), DateTime(2026, 12, 15));
      expect(parseDue('2027年1月5日まで', after: at), DateTime(2027, 1, 5));
    });
    test('day and month only fall after the meeting', () {
      expect(parseDue('20/12', after: at), DateTime(2026, 12, 20));
      expect(parseDue('5/1', after: at), DateTime(2027, 1, 5));
      expect(parseDue('1月10日', after: at), DateTime(2027, 1, 10));
    });
    test('words and impossible dates are not dates', () {
      expect(parseDue('thứ Sáu tuần sau', after: at), isNull);
      expect(parseDue('31/02/2027', after: at), isNull);
      expect(parseDue('', after: at), isNull);
    });
  });

  test('dated action items become all-day calendar events', () {
    final m = Meeting(
      id: '9',
      title: 'Họp dự án, quý 1',
      createdAt: DateTime(2026, 12, 7),
      audioFile: 'a.m4a',
      analysis: {
        'action_items': [
          {'task': 'Gửi báo giá', 'owner': 'Lan', 'due': '15/12/2026'},
          {'task': 'Gọi khách', 'owner': '', 'due': 'sớm'},
        ],
      },
    );
    final ics = actionItemsIcs(m, now: DateTime.utc(2026, 12, 7, 9))!;
    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect('BEGIN:VEVENT'.allMatches(ics), hasLength(1));
    expect(ics, contains('DTSTART;VALUE=DATE:20261215\r\n'));
    expect(ics, contains('DTEND;VALUE=DATE:20261216\r\n'));
    expect(ics, contains('SUMMARY:Gửi báo giá (Lan)\r\n'));
    expect(ics, contains(r'Họp dự án\, quý 1'));
    expect(ics, contains('DTSTAMP:20261207T090000Z'));
    for (final line in ics.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
  });

  test('no dated item, no calendar file', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
      analysis: {'action_items': []},
    );
    expect(actionItemsIcs(m), isNull);
  });
}
