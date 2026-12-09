import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/safe_file.dart';
import 'package:meetnote/storage.dart';

Meeting _meeting(String id, String title) => Meeting(
  id: id,
  title: title,
  createdAt: DateTime(2026, 12, 9),
  audioFile: 'audio.wav',
);

void main() {
  late Directory dir;
  final realRename = renameForTest;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp();
    MeetingStore.instance.useRoot(dir);
    fastRetriesForTest = true;
  });
  tearDown(() {
    renameForTest = realRename;
    fastRetriesForTest = false;
  });

  // What Windows does while OneDrive, an antivirus or a reader holds the file.
  FileSystemException denied(String to) => FileSystemException(
    'Cannot rename file',
    to,
    const OSError('Access is denied', 5),
  );

  test('a rename refused for a moment is tried again', () async {
    var refusals = 3;
    renameForTest = (from, to) async {
      if (refusals-- > 0) throw denied(to);
      await from.rename(to);
    };
    await MeetingStore.instance.save(_meeting('1', 'Lần đầu'));
    final m = await MeetingStore.instance.load('1');
    expect(m!.title, 'Lần đầu');
    // No temporary file is left behind.
    final names = Directory('${dir.path}/1').listSync().map((e) => e.path);
    expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
  });

  test('a rename that is always refused writes the file in place', () async {
    await MeetingStore.instance.save(_meeting('1', 'Cũ'));
    renameForTest = (from, to) async => throw denied(to);
    await MeetingStore.instance.save(_meeting('1', 'Mới'));
    expect((await MeetingStore.instance.load('1'))!.title, 'Mới');
    final names = Directory('${dir.path}/1').listSync().map((e) => e.path);
    expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
  });

  test('writes to one file run one after another, in order', () async {
    final f = File('${dir.path}/x.json');
    var inside = 0, most = 0;
    renameForTest = (from, to) async {
      inside++;
      most = inside > most ? inside : most;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await from.rename(to);
      inside--;
    };
    await Future.wait([
      for (var i = 0; i < 10; i++) writeFileSafely(f, jsonEncode({'n': i})),
    ]);
    expect(most, 1);
    expect(jsonDecode(await readFileSafely(f)), {'n': 9});
  });

  test('a read waits for a write to the same file', () async {
    final f = File('${dir.path}/y.json');
    await writeFileSafely(f, '"a"');
    final gate = Completer<void>();
    renameForTest = (from, to) async {
      await gate.future;
      await from.rename(to);
    };
    final write = writeFileSafely(f, '"b"');
    final read = readFileSafely(f);
    gate.complete();
    await write;
    expect(await read, '"b"');
  });
}
