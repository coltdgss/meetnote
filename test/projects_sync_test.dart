import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/search.dart';
import 'package:meetnote/services/drive.dart';
import 'package:meetnote/services/sync.dart';

DriveFile rf(String path, {int mtime = 1, int size = 10, String mod = 'r1'}) =>
    DriveFile(
      id: 'id-$path',
      name: path.split('/').last,
      mimeType: 'application/octet-stream',
      modifiedTime: mod,
      size: size,
      appProperties: {'mn': '1', 'path': path, 'mtime': '$mtime'},
    );

Map<String, SyncOp> ops(List<SyncAction> plan) => {
  for (final a in plan) a.path: a.op,
};

void main() {
  group('project tree', () {
    late Directory dir;
    final store = ProjectStore.instance;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('proj');
      store.dirOverride = dir;
      store.select(null);
      await store.load(force: true);
    });
    tearDown(() => dir.delete(recursive: true));

    test('allows three levels and no more', () async {
      final a = await store.create('Công ty A');
      final b = await store.create('Dự án B', parentId: a!.id);
      final c = await store.create('Hạng mục C', parentId: b!.id);
      expect(c, isNotNull);
      expect(store.tree.depth(c!.id), 3);
      expect(await store.create('Quá sâu', parentId: c.id), isNull);
      expect(store.tree.pathLabel(c.id), 'Công ty A › Dự án B › Hạng mục C');
    });

    test('filters a project with its sub-projects', () async {
      final a = await store.create('A');
      final b = await store.create('B', parentId: a!.id);
      await store.assign(['m1'], a.id);
      await store.assign(['m2'], b!.id);
      store.select(a.id);
      expect(store.shows('m1'), isTrue);
      expect(store.shows('m2'), isTrue);
      expect(store.shows('m3'), isFalse);
      store.select(b.id);
      expect(store.shows('m1'), isFalse);
      store.select(null, unfiled: true);
      expect(store.shows('m3'), isTrue);
      expect(store.count(a.id, ['m1', 'm2', 'm3']), 2);
    });

    test('deleting a project moves its meetings and children up', () async {
      final a = await store.create('A');
      final b = await store.create('B', parentId: a!.id);
      final c = await store.create('C', parentId: b!.id);
      await store.assign(['m1'], b.id);
      await store.delete(b.id);
      expect(store.tree.projectOf('m1'), a.id);
      expect(store.tree.get(c!.id)!.parentId, a.id);
      // Saved to disk and read back.
      await store.load(force: true);
      expect(store.tree.projectOf('m1'), a.id);
      expect(store.tree.get(b.id), isNull);
    });

    test('a project cannot move too deep or into itself', () async {
      final a = await store.create('A');
      final b = (await store.create('B', parentId: a!.id))!;
      final x = await store.create('X');
      await store.create('Y', parentId: x!.id);
      expect(store.tree.canMove(x.id, b.id, 3), isFalse); // 2 + 2 > 3
      expect(store.tree.canMove(x.id, a.id, 3), isTrue);
      expect(store.tree.canMove(a.id, b.id, 3), isFalse); // own child
    });

    test('merge keeps the newer side and fixes orphans', () {
      final t0 = DateTime(2026, 1, 1), t1 = DateTime(2026, 1, 2);
      final mine = ProjectTree(
        projects: {
          'p1': Project(id: 'p1', name: 'Old', updatedAt: t0),
          'p2': Project(id: 'p2', name: 'Child', parentId: 'p3', updatedAt: t1),
        },
        assign: {'m1': Assignment('p1', t1)},
      );
      final theirs = ProjectTree(
        projects: {
          'p1': Project(id: 'p1', name: 'New', updatedAt: t1),
          'p3': Project(id: 'p3', name: 'Gone', updatedAt: t1, deleted: true),
        },
        assign: {'m1': Assignment(null, t0), 'm2': Assignment('p1', t0)},
      );
      final m = ProjectTree.merge(mine, theirs);
      expect(m.get('p1')!.name, 'New');
      expect(m.get('p2')!.parentId, isNull);
      expect(m.projectOf('m1'), 'p1');
      expect(m.projectOf('m2'), 'p1');
      final round = ProjectTree.fromJson(
        jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>,
      );
      expect(round.get('p1')!.name, 'New');
    });
  });

  group('search', () {
    test('ignores case and Vietnamese accents', () {
      final m = Meeting(
        id: '1',
        title: 'Họp dự án Đà Nẵng',
        createdAt: DateTime(2026),
        audioFile: 'a.m4a',
        segments: [Segment(speaker: 'A', text: '見積もりを送ります', start: 0, end: 1)],
      );
      expect(meetingMatches(m, 'hop du an'), isTrue);
      expect(meetingMatches(m, 'DA NANG'), isTrue);
      expect(meetingMatches(m, '見積'), isTrue);
      expect(meetingMatches(m, 'hà nội'), isFalse);
      expect(meetingMatches(m, '  '), isTrue);
    });
  });

  group('sync plan', () {
    test('audio removed to free space stays on Drive', () {
      const a = 'meetings/1/audio.m4a';
      final state = {a: const SyncEntry('id-a', 1, 'r1')};
      final remote = {a: rf(a, mtime: 1)};
      expect(
        ops(planSync(local: {}, remote: remote, state: state, offloaded: {a})),
        isEmpty,
      );
      // Without the mark, a missing local file means it was deleted here.
      expect(ops(planSync(local: {}, remote: remote, state: state)), {
        a: SyncOp.deleteRemote,
      });
    });

    test('a meeting being processed is left alone, not deleted on Drive', () {
      const j = 'meetings/7/meeting.json';
      const other = 'meetings/8/meeting.json';
      final state = {
        j: const SyncEntry('id-j', 1, 'r1'),
        other: const SyncEntry('id-o', 1, 'r1'),
      };
      final remote = {j: rf(j, mtime: 1), other: rf(other, mtime: 1)};
      // The local scan skips busy meetings, so meeting 7 is missing here.
      expect(
        ops(
          planSync(
            local: {},
            remote: remote,
            state: state,
            busyMeetings: {'7'},
          ),
        ),
        {other: SyncOp.deleteRemote},
      );
    });

    test('first sync uploads local and downloads remote files', () {
      final plan = planSync(
        local: {'meetings/1/meeting.json': const LocalInfo(5, 10)},
        remote: {'meetings/2/meeting.json': rf('meetings/2/meeting.json')},
        state: {},
      );
      expect(ops(plan), {
        'meetings/1/meeting.json': SyncOp.upload,
        'meetings/2/meeting.json': SyncOp.download,
      });
    });

    test('identical files are only recorded', () {
      final plan = planSync(
        local: {'a': const LocalInfo(7, 10)},
        remote: {'a': rf('a', mtime: 7)},
        state: {},
      );
      expect(ops(plan), {'a': SyncOp.record});
    });

    test('follows changes and deletions since the last sync', () {
      final state = {
        'up': const SyncEntry('id-up', 1, 'r1'),
        'down': const SyncEntry('id-down', 1, 'r1'),
        'same': const SyncEntry('id-same', 1, 'r1'),
        'goneLocal': const SyncEntry('id-goneLocal', 1, 'r1'),
        'goneRemote': const SyncEntry('id-goneRemote', 1, 'r1'),
        'both': const SyncEntry('id-both', 1, 'r1'),
      };
      final plan = planSync(
        local: {
          'up': const LocalInfo(2, 10),
          'down': const LocalInfo(1, 10),
          'same': const LocalInfo(1, 10),
          'goneRemote': const LocalInfo(1, 10),
          'both': const LocalInfo(2, 10),
          'l1': const LocalInfo(1, 1),
          'l2': const LocalInfo(1, 1),
          'l3': const LocalInfo(1, 1),
          'l4': const LocalInfo(1, 1),
        },
        remote: {
          'up': rf('up'),
          'down': rf('down', mod: 'r2'),
          'same': rf('same'),
          'goneLocal': rf('goneLocal'),
          'both': rf('both', mod: 'r2', mtime: 3),
        },
        state: state,
      );
      final o = ops(plan);
      expect(o['up'], SyncOp.upload);
      expect(o['down'], SyncOp.download);
      expect(o.containsKey('same'), isFalse);
      expect(o['goneLocal'], SyncOp.deleteRemote);
      expect(o['goneRemote'], SyncOp.deleteLocal);
      expect(o['both'], SyncOp.download); // remote edit is newer
    });

    test('a meeting edited on both phones keeps both copies', () {
      const j = 'meetings/5/meeting.json';
      const waiting = 'meetings/6/meeting.json';
      final state = {
        j: const SyncEntry('id-j', 1, 'r1'),
        waiting: const SyncEntry('id-w', 1, 'r1'),
        'people/a.json': const SyncEntry('id-p', 1, 'r1'),
      };
      final plan = planSync(
        local: {
          j: const LocalInfo(2, 10),
          waiting: const LocalInfo(2, 10),
          'people/a.json': const LocalInfo(2, 10),
        },
        remote: {
          j: rf(j, mod: 'r2', mtime: 3),
          waiting: rf(waiting, mod: 'r2', mtime: 3),
          'people/a.json': rf('people/a.json', mod: 'r2', mtime: 3),
        },
        state: state,
        conflicts: {waiting},
      );
      final o = ops(plan);
      expect(o[j], SyncOp.conflict);
      // Still waiting for the user's choice: left alone.
      expect(o.containsKey(waiting), isFalse);
      // Other files: the newer edit still wins.
      expect(o['people/a.json'], SyncOp.download);
      expect(shouldSync('$j$conflictSuffix'), isFalse);
    });

    test('merges the project tree and learned data', () {
      final plan = planSync(
        local: {ProjectStore.fileName: const LocalInfo(5, 10)},
        remote: {ProjectStore.fileName: rf(ProjectStore.fileName, mtime: 6)},
        state: {},
      );
      expect(ops(plan)[ProjectStore.fileName], SyncOp.merge);
    });

    test('never deletes many local files at once', () {
      final local = {for (var i = 0; i < 10; i++) 'f$i': const LocalInfo(1, 1)};
      final state = {
        for (var i = 0; i < 10; i++) 'f$i': SyncEntry('id$i', 1, 'r1'),
      };
      final plan = planSync(local: local, remote: {}, state: state);
      expect(plan.every((a) => a.op == SyncOp.upload), isTrue);
    });

    test('skips temporary files and meetings in progress', () {
      expect(shouldSync('meetings/1/audio.ogg'), isTrue);
      expect(shouldSync('meetings/1/meeting.json.tmp'), isFalse);
      expect(shouldSync('.hidden/x'), isFalse);
      expect(shouldSync('meetnote-backup-20261209-1010.zip'), isFalse);
      expect(shouldSync('DA_CHUYEN_DU_LIEU.txt'), isTrue);
      expect(shouldSync('meetings/9/audio.ogg', busyMeetings: {'9'}), isFalse);
    });

    test('learned data from two phones is combined', () {
      final m = mergeLearned(
        {
          'glossary': '',
          'learnedTerms': ['Nexus'],
          'learnedFixes': {'a': 'b'},
        },
        {
          'glossary': 'Công ty X',
          'learnedTerms': ['nexus', 'Aqua'],
          'learnedFixes': {'a': 'c', 'd': 'e'},
        },
      );
      expect(m['glossary'], 'Công ty X');
      expect(m['learnedTerms'], ['Nexus', 'Aqua']);
      expect(m['learnedFixes'], {'a': 'b', 'd': 'e'});
    });
  });

  group('drive client', () {
    test('lists pages, uploads resumably and refreshes the token', () async {
      final calls = <String>[];
      var tokenUsed = <String>[];
      final client = MockClient.streaming((req, body) async {
        calls.add('${req.method} ${req.url.path}');
        tokenUsed.add(req.headers['Authorization'] ?? '');
        final bytes = await body.toBytes();
        http.StreamedResponse json(
          Object o, {
          int status = 200,
          Map<String, String>? h,
        }) => http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(o))),
          status,
          headers: {'content-type': 'application/json', ...?h},
        );
        if (req.headers['Authorization'] == 'Bearer old') {
          return json({'error': 'expired'}, status: 401);
        }
        if (req.url.path.endsWith('/files') && req.method == 'GET') {
          final page = req.url.queryParameters['pageToken'];
          return page == null
              ? json({
                  'nextPageToken': 'p2',
                  'files': [rfJson('a')],
                })
              : json({
                  'files': [rfJson('b')],
                });
        }
        if (req.url.path.startsWith('/upload') && req.method == 'POST') {
          expect(req.headers['X-Upload-Content-Length'], '3');
          return json({}, h: {'location': 'https://upload.example/session'});
        }
        if (req.url.host == 'upload.example') {
          expect(bytes, [1, 2, 3]);
          return json(rfJson('meetings/1/audio.ogg'));
        }
        return json({}, status: 404);
      });
      var token = 'old';
      final drive = DriveClient(
        token: () async => token,
        refresh: () async => token = 'new',
        hidden: false,
        client: client,
      );
      final files = await drive.listAll();
      expect(files.map((f) => f.path), ['a', 'b']);
      expect(tokenUsed.first, 'Bearer old');
      expect(tokenUsed.last, 'Bearer new');

      final tmp = await File(
        '${(await Directory.systemTemp.createTemp()).path}/audio.ogg',
      ).writeAsBytes([1, 2, 3]);
      final up = await drive.upload(
        tmp,
        name: 'audio.ogg',
        parent: 'folder',
        props: {'path': 'meetings/1/audio.ogg', 'mtime': '1'},
      );
      expect(up.path, 'meetings/1/audio.ogg');
      expect(calls.where((c) => c.startsWith('PUT')).length, 1);
    });
  });
}

Map<String, dynamic> rfJson(String path) => {
  'id': 'id-$path',
  'name': path.split('/').last,
  'mimeType': 'application/octet-stream',
  'modifiedTime': '2026-12-05T00:00:00Z',
  'size': '3',
  'appProperties': {'mn': '1', 'path': path, 'mtime': '1'},
};
