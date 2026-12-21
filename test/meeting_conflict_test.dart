import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/storage.dart';

Meeting _m(String title) => Meeting(
  id: '42',
  title: title,
  createdAt: DateTime(2026, 12, 21, 9),
  audioFile: 'audio.ogg',
  status: MeetingStatus.done,
);

void main() {
  late Directory dir;
  final store = MeetingStore.instance;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('conflict');
    store.useRoot(Directory('${dir.path}/meetings'));
    await store.save(_m('Bản máy này'));
    // What Drive sync leaves beside it when the other phone edited it too.
    await File('${dir.path}/meetings/42/meeting.json.conflict')
        .writeAsString(jsonEncode(_m('Bản máy kia').toJson()));
  });
  tearDown(() => dir.delete(recursive: true));

  test('the other copy is listed and can be read', () async {
    await store.list();
    expect(store.conflicts, {'42'});
    expect((await store.otherCopy('42'))!.title, 'Bản máy kia');
  });

  test('using the other copy replaces this one', () async {
    await store.resolveConflict('42', keepMine: false);
    expect((await store.load('42'))!.title, 'Bản máy kia');
    expect(await store.otherCopy('42'), isNull);
    expect(await store.conflictIds(), isEmpty);
  });

  test('keeping this copy drops the other one', () async {
    await store.resolveConflict('42', keepMine: true);
    expect((await store.load('42'))!.title, 'Bản máy này');
    expect(await store.otherCopy('42'), isNull);
    await store.list();
    expect(store.conflicts, isEmpty);
  });
}
