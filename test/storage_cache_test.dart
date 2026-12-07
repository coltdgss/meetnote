import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/search.dart';
import 'package:meetnote/storage.dart';

Meeting _meeting(String id, String text) => Meeting(
  id: id,
  title: 'Họp $id',
  createdAt: DateTime(2026, 1, int.parse(id)),
  audioFile: 'audio.m4a',
  segments: [Segment(speaker: 'A', text: text, start: 0, end: 1)],
);

void main() {
  final store = MeetingStore.instance;
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    store.useRoot(dir);
  });

  test('unchanged meetings are not read again', () async {
    await store.save(_meeting('1', 'giá thầu'));
    await store.save(_meeting('2', 'tiến độ'));
    final first = await store.list();
    final again = await store.list();
    expect(again.map((m) => m.id), ['2', '1']);
    expect(identical(first[0], again[0]), isTrue);
    expect(identical(first[1], again[1]), isTrue);
  });

  test('a saved, edited or deleted meeting is read again', () async {
    await store.save(_meeting('1', 'giá thầu'));
    await store.save(_meeting('2', 'tiến độ'));
    final first = await store.list();

    // Saved by the app.
    final m = _meeting('1', 'giá mới');
    await store.save(m);
    var now = await store.list();
    expect(now.firstWhere((x) => x.id == '1').segments.single.text, 'giá mới');
    expect(identical(now.firstWhere((x) => x.id == '2'), first[0]), isTrue);

    // Written by something else (a sync or a restore).
    final f = File('${dir.path}/2/meeting.json');
    final edited = _meeting('2', 'đã đổi hẳn nội dung')..title = 'Khác';
    await f.writeAsString(jsonEncode(edited.toJson()));
    now = await store.list();
    expect(now.firstWhere((x) => x.id == '2').title, 'Khác');

    await store.delete('1');
    now = await store.list();
    expect(now.map((x) => x.id), ['2']);
  });

  test('search still finds words without accents', () async {
    final m = _meeting('3', 'Chốt giá thầu dự án');
    expect(meetingMatches(m, 'gia thau'), isTrue);
    expect(meetingMatches(m, 'du an'), isTrue);
    expect(meetingMatches(m, 'khong co'), isFalse);
  });
}
