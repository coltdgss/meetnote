import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/meeting_file.dart';

Meeting _meeting() => Meeting(
  id: '1',
  title: 'Họp báo giá',
  createdAt: DateTime(2026, 12, 11, 9, 30),
  audioFile: 'a.m4a',
  durationSec: 125,
  meetingType: 'sales',
  attendees: const [Attendee(name: 'Lan')],
  speakerNames: {'A': 'Lan'},
  segments: [
    Segment(speaker: 'A', text: 'Giá là 5 triệu.', start: 3, end: 6),
    Segment(speaker: 'B', text: 'Hạn chót thứ Sáu.', start: 65, end: 68),
  ],
  analysis: {
    'overview': {
      'goal': 'Chốt giá',
      'participants': [
        {'speaker': 'A', 'name': 'Lan', 'role': 'sales'},
        {'speaker': 'B', 'name': '', 'role': 'khách hàng'},
      ],
      'key_facts': ['Giá 5 triệu (Lan)'],
    },
    'summary': 'Hai bên chốt giá.',
    'action_items': [
      {'task': 'Gửi báo giá', 'owner': 'Lan', 'due': 'thứ Sáu'},
    ],
  },
);

void main() {
  test('the whole meeting holds details, report and full transcript', () {
    final md = meetingMarkdown(_meeting());
    expect(md, contains('# Họp báo giá'));
    expect(md, contains('Lan (sales); B (khách hàng)'));
    expect(md, contains('- Giá 5 triệu (Lan)'));
    expect(md, contains('Hai bên chốt giá.'));
    expect(md, contains('Gửi báo giá'));
    expect(md, contains('[0:03] **Lan**: Giá là 5 triệu.'));
    expect(md, contains('[1:05] **B**: Hạn chót thứ Sáu.'));
  });

  test('plain text has no Markdown marks', () {
    final txt = markdownToText(meetingMarkdown(_meeting()));
    expect(txt, contains('Họp báo giá\n==='));
    expect(txt, contains('[0:03] Lan: Giá là 5 triệu.'));
    expect(txt, isNot(contains('**')));
    expect(txt, isNot(contains('## ')));
  });

  test('saving never overwrites an older file', () async {
    final dir = await Directory.systemTemp.createTemp('meetnote_save');
    addTearDown(() => dir.delete(recursive: true));
    final m = _meeting();
    final a = await saveMeetingFile(
      m,
      'md',
      title: 'Họp báo giá',
      fileName: 'Họp báo giá',
      dir: dir,
    );
    final b = await saveMeetingFile(
      m,
      'txt',
      title: 'Họp báo giá',
      fileName: 'Họp báo giá',
      dir: dir,
    );
    final c = await saveMeetingFile(
      m,
      'md',
      title: 'Họp báo giá',
      fileName: 'Họp báo giá',
      dir: dir,
    );
    expect(a.path, endsWith('Họp báo giá 2026-12-11.md'));
    expect(b.path, endsWith('Họp báo giá 2026-12-11.txt'));
    expect(c.path, endsWith('Họp báo giá 2026-12-11 (2).md'));
    expect(await a.readAsString(), contains('Hạn chót thứ Sáu.'));

    final docx = await meetingFileBytes(m, 'docx', title: 'Họp báo giá');
    final xml = utf8.decode(
      ZipDecoder().decodeBytes(docx).findFile('word/document.xml')!.content,
    );
    expect(xml, contains('Hạn chót thứ Sáu.'));
  });
}
