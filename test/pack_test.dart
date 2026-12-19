import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/pack.dart';

Meeting _m(String id, String title, DateTime at) => Meeting(
  id: id,
  title: title,
  createdAt: at,
  audioFile: 'audio.ogg',
  segments: [Segment(speaker: 'A', text: 'Xin chào $id', start: 1, end: 2)],
);

void main() {
  late Directory dir;
  late List<PackItem> items;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('meetnote_pack');
    final day = DateTime(2026, 12, 18, 9);
    final a1 = File('${dir.path}/a1.ogg')..writeAsBytesSync([1, 2, 3, 4]);
    final a2 = File('${dir.path}/a2.ogg')..writeAsBytesSync([5, 6]);
    items = [
      (
        meeting: _m('1', 'Họp: giá/N3', day),
        title: 'Họp: giá/N3',
        audioPath: a1.path,
      ),
      // Same title and day: must not overwrite the first one's files.
      (
        meeting: _m('2', 'Họp: giá/N3', day),
        title: 'Họp: giá/N3',
        audioPath: a2.path,
      ),
      // Recording already gone.
      (
        meeting: _m('3', 'LMS', day),
        title: 'LMS',
        audioPath: '${dir.path}/missing.ogg',
      ),
    ];
  });

  tearDown(() => dir.delete(recursive: true));

  test('file names are safe on every system', () {
    expect(safeFileName('Họp: giá/N3 *mới*'), 'Họp giá N3 mới');
    expect(safeFileName('  '), 'MeetNote');
    expect(safeFileName('x' * 80).length, 60);
  });

  test('counts only recordings that exist', () async {
    expect(await audioBytes(items), 6);
  });

  test('one .zip with a report per meeting and the recordings', () async {
    final out = Directory('${dir.path}/out');
    final files = await packMeetings(
      items,
      format: 'md',
      withAudio: true,
      zip: true,
      dir: out,
      zipName: 'MeetNote 2026-12-19 (3)',
    );
    expect(files, hasLength(1));
    expect(files.first.path, endsWith('MeetNote 2026-12-19 (3).zip'));
    final zip = ZipDecoder().decodeBytes(files.first.readAsBytesSync());
    final names = [for (final f in zip.files) f.name]..sort();
    expect(names, [
      'Họp giá N3 2026-12-18 (2).md',
      'Họp giá N3 2026-12-18 (2).ogg',
      'Họp giá N3 2026-12-18.md',
      'Họp giá N3 2026-12-18.ogg',
      'LMS 2026-12-18.md',
    ]);
    final md = zip.files.firstWhere((f) => f.name == 'LMS 2026-12-18.md');
    expect(utf8.decode(md.content), contains('Xin chào 3'));
    final ogg = zip.files.firstWhere(
      (f) => f.name == 'Họp giá N3 2026-12-18.ogg',
    );
    expect(ogg.content, [1, 2, 3, 4]);
    // Only the .zip is left behind.
    expect(out.listSync(), hasLength(1));

    // A second pack the same day does not overwrite the first.
    final again = await packMeetings(
      items.take(1).toList(),
      format: 'txt',
      withAudio: false,
      zip: true,
      dir: out,
      zipName: 'MeetNote 2026-12-19 (3)',
    );
    expect(again.first.path, endsWith('MeetNote 2026-12-19 (3) (2).zip'));
  });

  test('loose files: recordings shared from where they are', () async {
    final out = Directory('${dir.path}/send');
    final files = await packMeetings(
      items,
      format: 'docx',
      withAudio: true,
      zip: false,
      dir: out,
    );
    expect(
      [for (final f in files) f.path.split('/').last],
      [
        'Họp giá N3 2026-12-18.docx',
        'a1.ogg',
        'Họp giá N3 2026-12-18 (2).docx',
        'a2.ogg',
        'LMS 2026-12-18.docx',
      ],
    );
  });

  test('loose files saved on the phone get copies of the recordings', () async {
    final out = Directory('${dir.path}/saved');
    final files = await packMeetings(
      items.take(1).toList(),
      format: 'txt',
      withAudio: true,
      zip: false,
      dir: out,
      copyAudio: true,
    );
    expect(
      [for (final f in files) f.path],
      [
        '${out.path}/Họp giá N3 2026-12-18.txt',
        '${out.path}/Họp giá N3 2026-12-18.ogg',
      ],
    );
    expect(File(files.last.path).readAsBytesSync(), [1, 2, 3, 4]);
  });
}
