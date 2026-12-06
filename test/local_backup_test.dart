import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/services/local_backup.dart';
import 'package:meetnote/services/sync.dart';

Future<void> put(Directory d, String path, String text, {int? mtime}) async {
  final f = File('${d.path}/$path');
  await f.parent.create(recursive: true);
  await f.writeAsString(text);
  if (mtime != null) {
    await f.setLastModified(DateTime.fromMillisecondsSinceEpoch(mtime));
  }
}

Future<Directory> unzip(String zipPath, Directory into) async {
  final input = InputFileStream(zipPath);
  try {
    await extractArchiveToDisk(ZipDecoder().decodeStream(input), into.path);
  } finally {
    await input.close();
  }
  return into;
}

void main() {
  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('bk'));
  tearDown(() => root.delete(recursive: true));

  test('a backup restores on an empty phone with times kept', () async {
    final a = Directory('${root.path}/a')..createSync();
    final t = DateTime(2026, 12, 1).millisecondsSinceEpoch;
    await put(a, 'meetings/1/meeting.json', '{"id":"1"}', mtime: t);
    await put(a, 'meetings/1/audio.ogg', 'AUDIO', mtime: t);
    await put(a, 'people/people.json', '[]', mtime: t);
    await put(a, 'meetings/1/meeting.json.tmp', 'junk');
    final files = await scanBackupFiles(a);
    expect(files.keys, isNot(contains('meetings/1/meeting.json.tmp')));
    final zip = '${root.path}/b.zip';
    await writeBackupZip(a, files, zip);

    final b = Directory('${root.path}/b')..createSync();
    final un = await unzip(zip, Directory('${root.path}/un'));
    final r = await restoreFromDir(un, b);
    expect(r.added, 3);
    expect(File('${b.path}/meetings/1/audio.ogg').readAsStringSync(), 'AUDIO');
    expect(
      File('${b.path}/meetings/1/meeting.json').lastModifiedSync(),
      DateTime.fromMillisecondsSinceEpoch(t),
    );
    // Restoring again changes nothing.
    final again = await restoreFromDir(un, b);
    expect(again.changed, 0);
    expect(again.kept, 3);
  });

  test('keeps newer files on the phone and merges projects', () async {
    final un = Directory('${root.path}/un')..createSync();
    final docs = Directory('${root.path}/docs')..createSync();
    final old = DateTime(2026, 1, 1), newer = DateTime(2026, 6, 1);
    final backupTree = ProjectTree(
      projects: {
        'p1': Project(id: 'p1', name: 'Từ bản sao lưu', updatedAt: old),
      },
    );
    final phoneTree = ProjectTree(
      projects: {'p2': Project(id: 'p2', name: 'Trên máy', updatedAt: old)},
    );
    await put(un, 'meetings/1/meeting.json', 'backup');
    await put(un, ProjectStore.fileName, jsonEncode(backupTree.toJson()));
    await put(
      un,
      backupManifest,
      jsonEncode({
        'app': 'meetnote',
        'files': {
          'meetings/1/meeting.json': old.millisecondsSinceEpoch,
          ProjectStore.fileName: old.millisecondsSinceEpoch,
          '../escape.txt': 1,
        },
      }),
    );
    await put(
      docs,
      'meetings/1/meeting.json',
      'phone',
      mtime: newer.millisecondsSinceEpoch,
    );
    await put(docs, ProjectStore.fileName, jsonEncode(phoneTree.toJson()));
    final r = await restoreFromDir(un, docs);
    expect(
      File('${docs.path}/meetings/1/meeting.json').readAsStringSync(),
      'phone',
    );
    expect(r.kept, 1);
    expect(r.merged, 1);
    final merged = ProjectTree.fromJson(
      jsonDecode(
        File('${docs.path}/${ProjectStore.fileName}').readAsStringSync(),
      ) as Map<String, dynamic>,
    );
    expect(merged.get('p1'), isNotNull);
    expect(merged.get('p2'), isNotNull);
    expect(File('${root.path}/escape.txt').existsSync(), isFalse);
  });

  test('rejects a zip that is not a MeetNote backup', () async {
    final un = Directory('${root.path}/un')..createSync();
    await put(un, 'random.txt', 'x');
    expect(
      () => restoreFromDir(un, Directory('${root.path}/d')..createSync()),
      throwsFormatException,
    );
  });

  test('backup names sort by time', () {
    expect(
      backupFileName(DateTime(2026, 12, 6, 9, 5)),
      'meetnote-backup-20261206-0905.zip',
    );
  });
}
