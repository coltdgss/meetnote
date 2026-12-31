/// Whole sync runs against a small stand-in for Google Drive.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/screens/meeting_screen.dart';
import 'package:meetnote/services/prep_store.dart';
import 'package:meetnote/services/sync.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements HttpClient {
  _Client(this.real, this.port);
  final HttpClient real;
  final int port;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri u) => real.openUrl(
    method,
    u.replace(scheme: 'http', host: '127.0.0.1', port: port),
  );
  @override
  void close({bool force = false}) => real.close(force: force);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Over extends HttpOverrides {
  _Over(this.port);
  final int port;
  @override
  HttpClient createHttpClient(SecurityContext? c) =>
      _Client(super.createHttpClient(c), port);
}

class FakeDrive {
  final files = <String, Map<String, dynamic>>{};
  final body = <String, List<int>>{};
  final pending = <String, (String?, Map<String, dynamic>)>{};
  final log = <String>[];
  Future<void> Function(String path)? onPut;
  int n = 0;
  late HttpServer server;
  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      try {
        await handle(r);
      } catch (e, st) {
        log.add('ERR $e $st');
        r.response.statusCode = 500;
        await r.response.close();
      }
    });
  }

  Map<String, dynamic> put(String? id, Map<String, dynamic> meta, List<int> b) {
    id ??= 'f${n++}';
    final f = files[id] ?? {'id': id, 'parents': <String>[]};
    f.addAll(meta);
    f['size'] = '${b.length}';
    f['modifiedTime'] = 'T${n++}';
    f['mimeType'] ??= 'application/octet-stream';
    files[id] = f;
    body[id] = b;
    return f;
  }

  Future<void> handle(HttpRequest r) async {
    final data = [for (final x in await r.toList()) ...x];
    final p = r.uri.path;
    Object out = {};
    if (p == '/token') {
      out = {'access_token': 'a', 'expires_in': 3600};
    } else if (p.startsWith('/put/')) {
      final (id, meta) = pending.remove(p.substring(5))!;
      final path = (meta['appProperties'] as Map)['path'] as String;
      await onPut?.call(path);
      out = put(id, meta, data);
      log.add('upload $path');
    } else if (p.startsWith('/upload/drive/v3/files')) {
      final id = r.uri.pathSegments.length > 4 ? r.uri.pathSegments[4] : null;
      final k = '${n++}';
      pending[k] = (id, jsonDecode(utf8.decode(data)) as Map<String, dynamic>);
      r.response.headers.set('location', 'https://www.googleapis.com/put/$k');
    } else if (p == '/drive/v3/files' && r.method == 'GET') {
      out = {'files': files.values.where((f) => f['trashed'] != true).toList()};
    } else if (p == '/drive/v3/files' && r.method == 'POST') {
      out = put(
        null,
        jsonDecode(utf8.decode(data)) as Map<String, dynamic>,
        [],
      );
    } else {
      final id = r.uri.pathSegments.last;
      if (r.method == 'PATCH') {
        files[id]!['trashed'] = true;
        log.add('trash ${(files[id]!['appProperties'] as Map)['path']}');
      } else if (r.method == 'GET') {
        r.response.add(body[id]!);
        await r.response.close();
        return;
      }
    }
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(out));
    await r.response.close();
  }

  String text(String path) => utf8.decode(
    body[files.values.firstWhere(
      (f) =>
          f['trashed'] != true && (f['appProperties'] as Map)['path'] == path,
    )['id']]!,
  );
}

Meeting m(int i, [String t = 'goc']) => Meeting(
  id: 'x$i',
  title: t,
  createdAt: DateTime(2026, 12, i),
  audioFile: 'a.ogg',
  status: MeetingStatus.done,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs, support;
  final drive = FakeDrive();
  final store = MeetingStore.instance;

  setUpAll(() async {
    await HttpOverrides.runZoned(() => drive.start(), createHttpClient: null);
    docs = Directory.systemTemp.createTempSync('aud_docs');
    support = Directory.systemTemp.createTempSync('aud_sup');
    SharedPreferences.setMockInitialValues({
      'driveEmail': 'x@example.com',
      'driveMode': 'folder',
    });
    final ms =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    ms.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (c) async => c.method.contains('Support') ? support.path : docs.path,
    );
    ms.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (c) async {
        if (c.method != 'read') return null;
        final k = (c.arguments as Map)['key'];
        if (k == 'googleDesktopRefresh') return 'r';
        if (k == 'googleDesktopClient') {
          return '{"id":"a.apps.googleusercontent.com","secret":"s"}';
        }
        return null;
      },
    );
    HttpOverrides.global = _Over(drive.server.port);
    await Settings.instance.load();
    store.useRoot(Directory('${docs.path}/meetings'));
    ProjectStore.instance.dirOverride = docs;
    for (var i = 1; i <= 6; i++) {
      await store.save(m(i));
    }
  });

  tearDownAll(() async {
    HttpOverrides.global = null;
    await drive.server.close(force: true);
    docs.deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  test('first sync uploads everything', () async {
    await SyncService.instance.sync();
    expect(SyncService.instance.lastError, isNull);
    expect(drive.log.where((x) => x.contains('meeting.json')).length, 6);
  });

  test('an edit made during the upload still reaches Drive', () async {
    await store.save(m(1, 'sua lan 1'));
    drive.onPut = (p) async {
      if (p == 'meetings/x1/meeting.json') {
        drive.onPut = null;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await store.save(m(1, 'sua lan 2'));
      }
    };
    await SyncService.instance.sync();
    await SyncService.instance.sync();
    expect((await store.load('x1'))!.title, 'sua lan 2');
    expect(drive.text('meetings/x1/meeting.json'), contains('sua lan 2'));
  });

  test('an edit made while a newer copy downloads is not lost', () async {
    // Another phone changed x6; here the user edits x6 while x2 uploads.
    final f = drive.files.values.firstWhere(
      (f) => (f['appProperties'] as Map)['path'] == 'meetings/x6/meeting.json',
    );
    drive.put(
      f['id'] as String,
      {},
      utf8.encode(jsonEncode(m(6, 'may khac').toJson())),
    );
    await store.save(m(2, 'doi x2'));
    drive.onPut = (p) async {
      if (p == 'meetings/x2/meeting.json') {
        drive.onPut = null;
        await store.save(m(6, 'sua o may nay'));
      }
    };
    await SyncService.instance.sync();
    final here = (await store.load('x6'))!.title;
    final other = await store.otherCopy('x6');
    expect([here, other?.title], contains('sua o may nay'));
  });

  test('deleted elsewhere but edited here since: edit kept', () async {
    final f = drive.files.values.firstWhere(
      (f) => (f['appProperties'] as Map)['path'] == 'meetings/x5/meeting.json',
    );
    f['trashed'] = true;
    await store.save(m(5, 'vua sua'));
    await SyncService.instance.sync();
    expect((await store.load('x5'))?.title, 'vua sua');
  });

  test('data folder empty (drive unplugged): Drive is kept', () async {
    expect(drive.text('meetings/x5/meeting.json'), contains('vua sua'));
    drive.log.clear();
    for (final e in docs.listSync()) {
      e.deleteSync(recursive: true);
    }
    await Directory('${docs.path}/meetings').create();
    await SyncService.instance.sync();
    expect(drive.log.where((x) => x.startsWith('trash')), isEmpty);
    // And what Drive holds comes back into the folder.
    expect((await store.list()).length, 6);
  });

  test('a meeting deleted here is deleted on Drive', () async {
    await store.trash('x3');
    await SyncService.instance.sync();
    expect(drive.log, contains('trash meetings/x3/meeting.json'));
    expect((await store.list()).length, 5);
  });

  test('a meeting open on screen is not replaced under the user', () async {
    final f = drive.files.values.firstWhere(
      (f) =>
          f['trashed'] != true &&
          (f['appProperties'] as Map)['path'] == 'meetings/x4/meeting.json',
    );
    drive.put(
      f['id'] as String,
      {},
      utf8.encode(jsonEncode(m(4, 'may khac').toJson())),
    );
    MeetingScreen.openIds.add('x4');
    await SyncService.instance.sync();
    expect((await store.load('x4'))!.title, 'goc');
    MeetingScreen.openIds.remove('x4');
    await SyncService.instance.sync();
    expect((await store.load('x4'))!.title, 'may khac');
  });

  // The trash. A file on Drive, as the sync sees it.
  Map<String, dynamic>? onDrive(String path) => drive.files.values
      .where(
        (f) =>
            f['trashed'] != true && (f['appProperties'] as Map)['path'] == path,
      )
      .firstOrNull;
  File local(String path) => File('${docs.path}/$path');
  Future<void> sync() async {
    await SyncService.instance.sync();
    expect(SyncService.instance.lastError, isNull);
  }

  test('restored after its deletion was synced: on Drive again', () async {
    expect(onDrive('meetings/x3/meeting.json'), isNull);
    expect(await store.restoreFromTrash('x3'), isTrue);
    await sync();
    expect(onDrive('meetings/x3/meeting.json'), isNotNull);
    expect(await store.load('x3'), isNotNull);
  });

  test('deleted on another device: whole meeting in the trash', () async {
    await local('meetings/x2/a.ogg').writeAsString('am thanh');
    await sync();
    // The other device had removed the audio from itself: only the rest is
    // deleted on Drive.
    onDrive('meetings/x2/meeting.json')!['trashed'] = true;
    await sync();
    expect((await store.list()).map((x) => x.id), isNot(contains('x2')));
    final e = (await store.trashed()).single;
    expect([e.id, e.bySync, e.hasAudio], ['x2', true, true]);
    // The other device may restore it, so its audio stays on Drive.
    await sync();
    expect(onDrive('meetings/x2/a.ogg'), isNotNull);

    await store.restoreFromTrash('x2');
    await sync();
    expect(onDrive('meetings/x2/meeting.json'), isNotNull);
    expect(local('meetings/x2/a.ogg').existsSync(), isTrue);
  });

  test('a deletion half done elsewhere does not lose the audio', () async {
    onDrive('meetings/x2/a.ogg')!['trashed'] = true;
    await sync();
    expect(local('meetings/x2/a.ogg').existsSync(), isTrue);
    onDrive('meetings/x2/meeting.json')!['trashed'] = true;
    await sync();
    expect((await store.trashed()).single.hasAudio, isTrue);

    // Restored after another half: everything goes up again.
    await store.restoreFromTrash('x2');
    await sync();
    onDrive('meetings/x2/a.ogg')!['trashed'] = true;
    await store.trash('x2');
    await store.restoreFromTrash('x2');
    await sync();
    expect(onDrive('meetings/x2/a.ogg'), isNotNull);
  });

  test('restored on another device: leaves the trash here', () async {
    final old = onDrive('meetings/x2/meeting.json')!;
    final body = drive.body[old['id']]!;
    old['trashed'] = true;
    onDrive('meetings/x2/a.ogg')!['trashed'] = true;
    await sync();
    expect((await store.trashedIds()).keys, ['x2']);
    // It comes back without the audio, which only this device still has.
    drive.put(null, {'appProperties': old['appProperties']}, body);
    await sync();
    expect(await store.trashedIds(), isEmpty);
    expect(await store.load('x2'), isNotNull);
    expect(local('meetings/x2/a.ogg').existsSync(), isTrue);
    await sync();
    expect(onDrive('meetings/x2/a.ogg'), isNotNull);
  });

  test('audio moved to Drive stays there while in the trash', () async {
    final x2 = (await store.load('x2'))!..status = MeetingStatus.done;
    await store.save(x2);
    await sync();
    expect(await SyncService.instance.offloadAudio(1), greaterThan(0));
    expect(local('meetings/x2/a.ogg').existsSync(), isFalse);
    await store.trash('x2');
    await sync();
    expect(onDrive('meetings/x2/meeting.json'), isNull);
    expect(onDrive('meetings/x2/a.ogg'), isNotNull);

    await store.restoreFromTrash('x2');
    await sync();
    expect(SyncService.instance.isOffloaded(x2), isTrue);
    await SyncService.instance.restoreAudio(x2);
    expect(await local('meetings/x2/a.ogg').readAsString(), 'am thanh');

    // Removed for good: gone from Drive too.
    await SyncService.instance.offloadAudio(1);
    await store.trash('x2');
    await sync();
    await store.deleteFromTrash('x2');
    await sync();
    expect(onDrive('meetings/x2/a.ogg'), isNull);
  });

  group('scheduled meetings', () {
    final preps = PrepStore.instance;
    Map<String, dynamic> onDrive() => drive.files.values.firstWhere(
      (f) =>
          f['trashed'] != true &&
          (f['appProperties'] as Map)['path'] == PrepStore.syncPath,
    );
    void otherPhoneSaves(List<MeetingPrep> l) => drive.put(
      onDrive()['id'] as String,
      {},
      utf8.encode(jsonEncode([for (final p in l) p.toJson()])),
    );
    MeetingPrep other(String id, String name) => MeetingPrep(
      id: id,
      name: name,
      startAt: DateTime(2027, 1, 5, 9),
      updatedAt: DateTime.now(),
    );
    List<String> names() => [for (final p in preps.preps) p.name]..sort();

    test('one made on another phone shows here and is not lost', () async {
      await preps.reload();
      final a = await preps.save(MeetingPrep(name: 'A'));
      await SyncService.instance.sync();
      otherPhoneSaves([a, other('b', 'B')]);
      var told = 0;
      void count() => told++;
      preps.addListener(count);
      await SyncService.instance.sync();
      preps.removeListener(count);
      expect(SyncService.instance.lastError, isNull);
      expect(names(), ['A', 'B']);
      // The reminders are planned again when the store says so.
      expect(told, greaterThan(0));
      await preps.save(MeetingPrep(name: 'C'));
      await SyncService.instance.sync();
      expect(names(), ['A', 'B', 'C']);
      expect(drive.text(PrepStore.syncPath), contains('"B"'));
    });

    test('new ones on both phones are both kept, a deleted one goes', () async {
      final a = preps.preps.firstWhere((p) => p.name == 'A');
      final b = preps.preps.firstWhere((p) => p.name == 'B');
      final c = preps.preps.firstWhere((p) => p.name == 'C');
      await preps.delete(a.id);
      await preps.save(MeetingPrep(name: 'D'));
      otherPhoneSaves([a, b, c, other('e', 'E')]);
      await SyncService.instance.sync();
      expect(SyncService.instance.lastError, isNull);
      expect(names(), ['B', 'C', 'D', 'E']);
    });
  });
}
