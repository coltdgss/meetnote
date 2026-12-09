import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/data_folder.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root, documents, downloads;
  late SharedPreferences prefs;

  setUp(() async {
    root = await Directory.systemTemp.createTemp();
    documents = Directory('${root.path}/Documents')..createSync();
    downloads = Directory('${root.path}/Downloads')..createSync();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  tearDown(() => root.delete(recursive: true));

  void oldData() {
    File('${documents.path}/MeetNote/meetings/1/meeting.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"1"}');
    File('${documents.path}/MeetNote/meetings/1/audio.wav')
        .writeAsBytesSync([1, 2, 3]);
    File('${documents.path}/MeetNote/projects.json').writeAsStringSync('{}');
    File('${documents.path}/MeetNote/meetings/1/meeting.json.tmp')
        .writeAsStringSync('half');
  }

  Future<Directory> resolve() => resolveDesktopDataDir(
    prefs: prefs,
    documents: documents,
    downloads: downloads,
  );

  test('a new install keeps data in Downloads\\MeetNote', () async {
    final d = await resolve();
    expect(d.path, '${downloads.path}/MeetNote');
    expect(d.existsSync(), isTrue);
    expect(prefs.getString(dataDirPref), d.path);
  });

  test('data in Documents is copied once and the old folder kept', () async {
    oldData();
    // A backup saved there before must stay.
    File('${downloads.path}/MeetNote/meetnote-backup-20261201-0900.zip')
      ..createSync(recursive: true)
      ..writeAsStringSync('zip');
    final d = await resolve();
    expect(
      File('${d.path}/meetings/1/meeting.json').readAsStringSync(),
      '{"id":"1"}',
    );
    expect(File('${d.path}/meetings/1/audio.wav').readAsBytesSync(), [1, 2, 3]);
    expect(File('${d.path}/projects.json').existsSync(), isTrue);
    expect(File('${d.path}/meetings/1/meeting.json.tmp').existsSync(), isFalse);
    expect(
      File('${d.path}/meetnote-backup-20261201-0900.zip').existsSync(),
      isTrue,
    );
    // Old data untouched, with a note on where it went.
    expect(
      File('${documents.path}/MeetNote/meetings/1/audio.wav').existsSync(),
      isTrue,
    );
    expect(
      File('${documents.path}/MeetNote/$movedNoteName').readAsStringSync(),
      contains(d.path),
    );
    expect(Directory('${d.path}.copying').existsSync(), isFalse);

    // Next start: the saved folder, nothing copied again.
    File('${d.path}/meetings/1/meeting.json').writeAsStringSync('{"id":"new"}');
    final again = await resolve();
    expect(again.path, d.path);
    expect(
      File('${d.path}/meetings/1/meeting.json').readAsStringSync(),
      '{"id":"new"}',
    );
  });

  test('a copy that fails keeps using Documents and tries again', () async {
    oldData();
    // Something in the way of the new folder: a file where it should be.
    File('${downloads.path}/MeetNote').writeAsStringSync('in the way');
    final d = await resolve();
    expect(d.path, '${documents.path}/MeetNote');
    expect(prefs.getString(dataDirPref), isNull);
    expect(
      Directory('${downloads.path}/MeetNote.copying').existsSync(),
      isFalse,
    );
  });

  test('a folder the user picks gets a MeetNote folder inside', () {
    expect(dataDirInside('D:\\Work').path, endsWith('MeetNote'));
    expect(dataDirInside('/x/MeetNote/').path, '/x/MeetNote');
  });

  test('switching copies the data, or uses data already there', () async {
    oldData();
    final from = Directory('${documents.path}/MeetNote');
    final to = Directory('${root.path}/Other/MeetNote');
    await switchDataDir(from, to);
    expect(File('${to.path}/meetings/1/audio.wav').existsSync(), isTrue);
    expect(prefs.getString(dataDirPref), to.path);

    final third = Directory('${root.path}/Third/MeetNote');
    File('${third.path}/meetings/9/meeting.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"9"}');
    await switchDataDir(to, third);
    expect(Directory('${third.path}/meetings/1').existsSync(), isFalse);
    expect(prefs.getString(dataDirPref), third.path);
  });
}
