import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote_lite/drive_backup.dart';
import 'package:meetnote_lite/drive_net.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/recording_now.dart';
import 'package:meetnote_lite/settings.dart';
import 'package:meetnote_lite/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Google Drive, as far as this app uses it, kept in memory.
class FakeDrive {
  final files = <String, Map<String, dynamic>>{};
  final uploads = <String, BytesBuilder>{};
  final requests = <String>[];
  var next = 0;
  int? failWith;

  String _id() => 'f${next++}';

  List<Map<String, dynamic>> get live => files.values.where((f) => f['trashed'] != true).toList();

  Map<String, dynamic> _meta(Map<String, dynamic> f) => {
        'id': f['id'],
        'name': f['name'],
        'mimeType': f['mimeType'],
        if (f['bytes'] != null) 'size': '${(f['bytes'] as List<int>).length}',
        'appProperties': f['appProperties'] ?? {},
      };

  http.Response _json(Object j, [int status = 200, Map<String, String>? headers]) =>
      http.Response(jsonEncode(j), status, headers: {'content-type': 'application/json', ...?headers});

  MockClient get client => MockClient((r) async {
        requests.add('${r.method} ${r.url.path}');
        expect(r.url.host, DriveApi.host);
        if (failWith != null) return http.Response('{}', failWith!);
        expect(r.headers['Authorization'], 'Bearer t');
        final p = r.url.path;
        final q = r.url.queryParameters;
        if (p == '/drive/v3/about') return _json({'user': {'emailAddress': 'me@example.com'}});
        if (r.method == 'GET' && p == '/drive/v3/files') {
          final query = q['q']!;
          Iterable<Map<String, dynamic>> hits;
          final parent = RegExp(r"'([^']+)' in parents").firstMatch(query);
          if (parent != null) {
            hits = live.where((f) => (f['parents'] as List).contains(parent[1]));
          } else {
            final tag = RegExp(r"key='(\w+)' and value='(\w+)'").firstMatch(query)!;
            hits = live.where((f) => (f['appProperties'] ?? {})[tag[1]] == tag[2]);
          }
          return _json({'files': hits.map(_meta).toList()});
        }
        if (r.method == 'GET' && p.startsWith('/drive/v3/files/')) {
          final f = files[p.split('/').last];
          if (f == null) return http.Response('{}', 404);
          if (q['alt'] == 'media') return http.Response.bytes(f['bytes'] as List<int>, 200);
          return _json({'id': f['id'], 'trashed': f['trashed'] == true});
        }
        if (r.method == 'POST' && p == '/drive/v3/files') {
          final b = jsonDecode(r.body) as Map<String, dynamic>;
          final id = _id();
          files[id] = {'id': id, ...b, 'parents': b['parents'] ?? ['root']};
          return _json({'id': id});
        }
        if (r.method == 'PATCH' && p.startsWith('/drive/v3/files/')) {
          final f = files[p.split('/').last];
          if (f == null) return http.Response('{}', 404);
          f['name'] = (jsonDecode(r.body) as Map)['name'];
          return _json({'id': f['id']});
        }
        if (p.startsWith('/upload/drive/v3/files') && q['uploadType'] == 'resumable') {
          final b = jsonDecode(r.body) as Map<String, dynamic>;
          String id;
          if (r.method == 'PATCH') {
            id = p.split('/').last;
            if (files[id] == null || files[id]!['trashed'] == true) return http.Response('{}', 404);
          } else {
            final parent = (b['parents'] as List).single as String;
            if (files[parent] == null || files[parent]!['trashed'] == true) return http.Response('{}', 404);
            id = _id();
            files[id] = {'id': id, 'name': b['name'], 'parents': [parent], 'mimeType': 'application/octet-stream', 'bytes': <int>[]};
          }
          uploads[id] = BytesBuilder();
          return _json({}, 200, {'location': 'https://${DriveApi.host}/upload/drive/v3/files?upload_id=$id'});
        }
        if (r.method == 'PUT' && q['upload_id'] != null) {
          final id = q['upload_id']!;
          uploads[id]!.add(r.bodyBytes);
          final range = RegExp(r'bytes (\d+)-(\d+)/(\d+)').firstMatch(r.headers['Content-Range']!);
          if (range != null && int.parse(range[2]!) + 1 < int.parse(range[3]!)) {
            return http.Response('', 308);
          }
          files[id]!['bytes'] = uploads.remove(id)!.takeBytes();
          return _json({'id': id});
        }
        fail('unexpected ${r.method} ${r.url}');
      });

  Map<String, dynamic>? byName(String name, {String? parent}) => live
      .where((f) => f['name'] == name && (parent == null || (f['parents'] as List).contains(parent)))
      .firstOrNull;

  String text(String id) => utf8.decode(files[id]!['bytes'] as List<int>);
}

late Directory tmp;
late FakeDrive drive;

Backup backup({bool metered = false, String? token = 't'}) => Backup(
      api: (t) => DriveApi(t, client: drive.client, chunk: 256 * 1024),
      token: () async => token,
      unmetered: () async => !metered,
    );

Future<Meeting> meeting(String name, {int audioBytes = 1000}) async {
  final m = await Store.i.create(name: name, project: 'P', language: 'vi');
  m.durationSec = 65;
  await Store.i.save(m);
  await Store.i.saveTranscript(m, [Segment(start: 0, end: 2, text: 'xin chào $name')]);
  await File('${m.folder}/audio/part-001.wav').writeAsBytes(List.filled(audioBytes, 7));
  return m;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'backup_on': true});
    await Settings.init();
    tmp = await Directory.systemTemp.createTemp('backup');
    await Store.initAt('${tmp.path}/phone1');
    drive = FakeDrive();
  });
  tearDown(() => tmp.delete(recursive: true));

  test('sends each meeting once, then only what changed', () async {
    final m = await meeting('Họp tuần', audioBytes: 600 * 1024);
    expect(await backup().run(), BackupStatus.done);

    final root = drive.byName(Backup.rootName)!;
    expect(root['appProperties'], {'meetnote': 'root'});
    final folder = drive.byName(Directory(m.folder).uri.pathSegments.where((s) => s.isNotEmpty).last, parent: root['id'] as String)!;
    expect(folder['appProperties'], {'meetnoteId': m.id});
    expect(drive.byName('meeting.json', parent: folder['id'] as String), isNotNull);
    final t = drive.byName('transcript.json', parent: folder['id'] as String)!;
    final audio = drive.byName('audio', parent: folder['id'] as String)!;
    final wav = drive.byName('part-001.wav', parent: audio['id'] as String)!;
    expect((wav['bytes'] as List).length, 600 * 1024, reason: 'sent in three pieces');
    expect(Settings.backupAccount, 'me@example.com');
    expect(Settings.backupLast, isNotEmpty);

    drive.requests.clear();
    expect(await backup().run(), BackupStatus.done);
    expect(drive.requests.where((r) => r.contains('upload')), isEmpty);

    await Store.i.saveTranscript(m, [Segment(start: 0, end: 2, text: 'đã sửa')]);
    drive.requests.clear();
    await backup().run();
    expect(drive.requests.where((r) => r.startsWith('PATCH /upload')).length, 2, reason: 'transcript and meeting.json');
    expect(drive.text(t['id'] as String), contains('đã sửa'));
    expect(drive.live.where((f) => f['name'] == 'transcript.json').length, 1);
  });

  test('a renamed meeting renames its folder on Drive', () async {
    final m = await meeting('Cũ');
    await backup().run();
    m.name = 'Mới';
    await Store.i.rename(m);
    await backup().run();
    expect(drive.byName(Store.folderName(m)), isNotNull);
    expect(drive.live.where((f) => f['appProperties']?['meetnoteId'] == m.id).length, 1);
  });

  test('a new phone gets the meetings and word lists back', () async {
    final m = await meeting('Họp A', audioBytes: 300 * 1024);
    await Settings.setWordsJson('{"":{"words":["Ikusei"],"fixes":[]}}');
    await backup().run();

    SharedPreferences.setMockInitialValues({'backup_on': true});
    await Settings.init();
    await Store.initAt('${tmp.path}/phone2');
    expect(await Store.i.list(), isEmpty);

    expect(await backup().run(restore: true), BackupStatus.done);
    final back = await Store.i.list();
    expect(back.map((x) => x.id), [m.id]);
    expect((await Store.i.transcript(back.single)).single.text, 'xin chào Họp A');
    expect(Store.i.audioParts(back.single).single.lengthSync(), 300 * 1024);
    expect(Settings.wordsJson, contains('Ikusei'));

    // Nothing comes back twice, and nothing is sent again.
    drive.requests.clear();
    await backup().run(restore: true);
    expect((await Store.i.list()).length, 1);
    expect(drive.requests.where((r) => r.contains('upload') || r.startsWith('POST')), isEmpty);
  });

  test('after a reinstall, files already on Drive are not doubled', () async {
    await meeting('Họp B');
    await backup().run();
    await File('${Store.i.root}/backup_state.json').delete();
    drive.requests.clear();
    await backup().run();
    expect(drive.live.where((f) => f['name'] == Backup.rootName).length, 1);
    expect(drive.live.where((f) => f['name'] == 'meeting.json').length, 1);
    expect(drive.live.where((f) => f['name'] == 'part-001.wav').length, 1);
  });

  test('a meeting deleted on Drive is sent again', () async {
    final m = await meeting('Họp C');
    await backup().run();
    drive.files.values.firstWhere((f) => f['appProperties']?['meetnoteId'] == m.id)['trashed'] = true;
    await backup().run();
    final again = drive.live.where((f) => f['appProperties']?['meetnoteId'] == m.id).single;
    expect(drive.byName('transcript.json', parent: again['id'] as String), isNotNull);
  });

  test('text only when the user leaves the recordings out', () async {
    await Settings.setBackupAudio(false);
    await meeting('Họp D');
    await backup().run();
    expect(drive.byName('part-001.wav'), isNull);
    expect(drive.byName('transcript.json'), isNotNull);
  });

  test('waits for Wi-Fi, and asks to sign in again when access is gone', () async {
    await meeting('Họp E');
    expect(await backup(metered: true).run(), BackupStatus.waitingWifi);
    expect(drive.requests, isEmpty);
    expect(await backup(metered: true).run(force: true), BackupStatus.done);

    expect(await backup(token: null).run(), BackupStatus.needsSignIn);
    drive.failWith = 401;
    expect(await backup().run(), BackupStatus.needsSignIn);
  });

  test('off means nothing is sent', () async {
    await Settings.setBackupOn(false);
    await meeting('Họp F');
    expect(await backup().run(), BackupStatus.off);
    expect(drive.requests, isEmpty);
  });

  test('a meeting being recorded waits', () async {
    final m = await meeting('Họp G');
    recordingNow.value = m.id;
    await backup().run();
    expect(drive.byName('meeting.json'), isNull);
    recordingNow.value = null;
    await backup().run();
    expect(drive.byName('meeting.json'), isNotNull);
  });

  test('names from Drive cannot reach outside the meeting folder', () {
    expect(safeName('2026-12-14_0905_Họp'), isTrue);
    for (final bad in ['../x', '.hidden', 'a/b', r'a\b', '']) {
      expect(safeName(bad), isFalse, reason: bad);
    }
    expect(restorable('transcript.original.json'), isTrue);
    expect(restorable('../meeting.json'), isFalse);
    expect(restorable('evil.sh'), isFalse);
    expect(restorableAudio('part-001.wav'), isTrue);
    expect(restorableAudio('../part.wav'), isFalse);
  });
}
