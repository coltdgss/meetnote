import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/services/edit_history.dart';
import 'package:meetnote/services/local_backup.dart';
import 'package:meetnote/services/sync.dart';
import 'package:meetnote/storage.dart';
import 'package:meetnote/screens/upcoming_card.dart';

Meeting mk() => Meeting(
  id: 'u',
  title: 'T',
  createdAt: DateTime(2026),
  audioFile: 'audio.wav',
  segments: [Segment(speaker: 'A', text: 'ban cu', start: 0, end: 2)],
  livePending: true,
  liveStt: 'soniox',
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('undo keeps the compressed audio file', () {
    final m = mk();
    final h = EditHistory()..record(m, 'rename');
    m.title = 'T2';
    m.audioFile = 'audio.ogg';
    m.livePending = false;
    applyUndo(m, h.undo()!, reportChanged: true);
    expect([m.audioFile, m.livePending], ['audio.ogg', false]);
  });
  test('undo of a rename keeps a new transcript', () {
    final m = mk();
    final h = EditHistory()..record(m, 'rename');
    m.title = 'T2';
    m.segments = [Segment(speaker: 'A', text: 'ban moi', start: 0, end: 2)];
    applyUndo(m, h.undo()!, reportChanged: true, transcriptChanged: true);
    expect(m.title, 'T');
    expect(m.segments.single.text, 'ban moi');
  });
  test('a meeting restored after deletion can be edited', () async {
    final d = Directory.systemTemp.createTempSync('r11');
    final s = MeetingStore.instance..useRoot(Directory('${d.path}/meetings'));
    await s.save(mk());
    final un = Directory('${d.path}/un');
    File('${un.path}/meetings/u/meeting.json')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        File('${d.path}/meetings/u/meeting.json').readAsBytesSync(),
      );
    File('${un.path}/$backupManifest').writeAsStringSync(
      jsonEncode({
        'app': 'meetnote',
        'files': {'meetings/u/meeting.json': 1000},
      }),
    );
    await s.delete('u');
    await restoreFromDir(un, d);
    final m = (await s.load('u'))!..title = 'sua sau khi khoi phuc';
    await s.save(m);
    expect((await s.load('u'))!.title, 'sua sau khi khoi phuc');
  });
  test('damaged projects.json is not overwritten silently', () async {
    final d = Directory.systemTemp.createTempSync('p12');
    final p = ProjectStore.instance..dirOverride = d;
    final f = File('${d.path}/projects.json');
    await f.writeAsString(
      '{"projects": [ {"id":"p1","name":"Du an quan trong"',
    );
    await p.load(force: true);
    await p.create('moi');
    final all = d
        .listSync(recursive: true)
        .whereType<File>()
        .map((x) => x.readAsStringSync())
        .join();
    expect(all, contains('Du an quan trong'));
  });
  test('a learned term removed on one device stays removed on the other', () {
    // Phone A removed y and uploaded; phone B downloads the file and joins
    // it with its own settings (sync.dart, learnedChanged).
    final fromA = <String, dynamic>{
      'learnedTerms': ['x'],
    };
    final settingsB = <String, dynamic>{
      'learnedTerms': ['x', 'y'],
    };
    final r = mergeLearned(
      settingsB,
      fromA,
      base: {
        'learnedTerms': ['x', 'y'],
      },
    );
    expect(r['learnedTerms'], ['x']);
    // New on either side since the last sync: kept.
    final both = mergeLearned(
      {
        'learnedTerms': ['x', 'b'],
        'learnedFixes': {'s': 'moi'},
      },
      {
        'learnedTerms': ['x', 'a'],
      },
      base: {
        'learnedTerms': ['x'],
        'learnedFixes': <String, String>{},
      },
    );
    expect(both['learnedTerms'], ['x', 'b', 'a']);
    expect(both['learnedFixes'], {'s': 'moi'});
  });
  test('tomorrow label on the day clocks go forward', () {
    // TZ=America/New_York: 8 Mar 2026 has 23 hours.
    final l = whenLabel(DateTime(2026, 3, 9, 9), DateTime(2026, 3, 8, 9));
    final today = whenLabel(DateTime(2026, 3, 8, 9), DateTime(2026, 3, 8, 9));
    expect(l, isNot(today));
  });
}
