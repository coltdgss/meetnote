import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// The second door to the internet, used only when the user turns on
/// backup to their own Google Drive. It talks to one host, Google's Drive
/// API, with the user's own sign-in, and can only see the files this app
/// created there (the drive.file permission). No server of ours is
/// involved, and nothing here goes to ad or analytics code.
class DriveApi {
  DriveApi(this.token, {http.Client? client, this.chunk = 8 * 1024 * 1024})
      : assert(chunk % (256 * 1024) == 0),
        _c = client ?? http.Client();

  static const host = 'www.googleapis.com';

  /// Files this app made, and nothing else in the user's Drive.
  static const scope = 'https://www.googleapis.com/auth/drive.file';

  static const folderType = 'application/vnd.google-apps.folder';

  /// Pieces of a big file sent per request, so a recording of hours never
  /// sits in memory whole. Drive wants multiples of 256 KB.
  final int chunk;

  final String token;
  final http.Client _c;

  Map<String, String> get _auth => {'Authorization': 'Bearer $token'};

  static Uri _api(String path, [Map<String, String>? query]) {
    if (!path.startsWith('/drive/v3/') && !path.startsWith('/upload/drive/v3/')) {
      throw StateError('Not a Drive address: $path');
    }
    return Uri.https(host, path, query);
  }

  void close() => _c.close();

  static void _ok(http.BaseResponse r, String what) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    final body = r is http.Response ? r.body : '';
    throw DriveError(r.statusCode, what, full: body.contains('storageQuotaExceeded'));
  }

  /// The account's email, to show the user where the backup goes.
  Future<String> accountEmail() async {
    final r = await _c.get(_api('/drive/v3/about', {'fields': 'user(emailAddress)'}), headers: _auth);
    _ok(r, 'about');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return ((j['user'] as Map?)?['emailAddress'] as String?) ?? '';
  }

  /// Files and folders in [parent] (not in the bin), with their app tags.
  Future<List<DriveFile>> list(String parent) async {
    final out = <DriveFile>[];
    String? page;
    do {
      final r = await _c.get(
        _api('/drive/v3/files', {
          'q': "'$parent' in parents and trashed = false",
          'fields': 'nextPageToken,files(id,name,mimeType,size,appProperties)',
          'pageSize': '1000',
          'spaces': 'drive',
          'pageToken': ?page,
        }),
        headers: _auth,
      );
      _ok(r, 'list');
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      for (final f in (j['files'] as List? ?? const [])) {
        out.add(DriveFile.fromJson(f as Map<String, dynamic>));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  /// This app's top folder, found by its tag, if it is still there.
  Future<DriveFile?> findRoot(String tag) async {
    final r = await _c.get(
      _api('/drive/v3/files', {
        'q': "appProperties has { key='meetnote' and value='$tag' } and trashed = false",
        'fields': 'files(id,name,mimeType,size,appProperties)',
        'spaces': 'drive',
      }),
      headers: _auth,
    );
    _ok(r, 'find');
    final files = (jsonDecode(r.body) as Map<String, dynamic>)['files'] as List? ?? const [];
    return files.isEmpty ? null : DriveFile.fromJson(files.first as Map<String, dynamic>);
  }

  Future<String> createFolder(String name, {String? parent, Map<String, String>? tags}) async {
    final r = await _c.post(
      _api('/drive/v3/files', {'fields': 'id'}),
      headers: {..._auth, 'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode({
        'name': name,
        'mimeType': folderType,
        if (parent != null) 'parents': [parent],
        'appProperties': ?tags,
      }),
    );
    _ok(r, 'folder');
    return (jsonDecode(r.body) as Map<String, dynamic>)['id'] as String;
  }

  /// The file or folder is there and not in the trash.
  Future<bool> exists(String id) async {
    final r = await _c.get(_api('/drive/v3/files/$id', {'fields': 'id,trashed'}), headers: _auth);
    if (r.statusCode == 404) return false;
    _ok(r, 'get');
    return (jsonDecode(r.body) as Map<String, dynamic>)['trashed'] != true;
  }

  Future<void> rename(String id, String name) async {
    final r = await _c.patch(
      _api('/drive/v3/files/$id'),
      headers: {..._auth, 'Content-Type': 'application/json; charset=UTF-8'},
      body: jsonEncode({'name': name}),
    );
    _ok(r, 'rename');
  }

  /// Uploads [file] as [name] in [parent], or as a new version of
  /// [replaceId]. Sent in pieces through a resumable upload.
  Future<String> upload(File file, String name, String parent, {String? replaceId}) async {
    final len = await file.length();
    final start = http.Request(
      replaceId == null ? 'POST' : 'PATCH',
      _api(
        replaceId == null ? '/upload/drive/v3/files' : '/upload/drive/v3/files/$replaceId',
        {'uploadType': 'resumable', 'fields': 'id'},
      ),
    )
      ..headers.addAll({
        ..._auth,
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Type': 'application/octet-stream',
        'X-Upload-Content-Length': '$len',
      })
      ..body = jsonEncode({
        'name': name,
        if (replaceId == null) 'parents': [parent],
      });
    final s = await _c.send(start);
    await s.stream.drain<void>();
    _ok(s, 'upload start');
    final at = s.headers['location'];
    final where = at == null ? null : Uri.parse(at);
    if (where == null || where.host != host) throw DriveError(0, 'upload address');
    final raf = await file.open();
    try {
      var sent = 0;
      while (true) {
        final n = (len - sent) < chunk ? len - sent : chunk;
        final bytes = n == 0 ? Uint8List(0) : await raf.read(n);
        final req = http.Request('PUT', where)
          ..headers.addAll({
            ..._auth,
            'Content-Range': len == 0
                ? 'bytes */0'
                : 'bytes $sent-${sent + bytes.length - 1}/$len',
          })
          ..bodyBytes = bytes;
        final res = await http.Response.fromStream(await _c.send(req));
        sent += bytes.length;
        if (res.statusCode == 308 && sent < len) continue;
        _ok(res, 'upload');
        return (jsonDecode(res.body) as Map<String, dynamic>)['id'] as String;
      }
    } finally {
      await raf.close();
    }
  }

  /// Writes the file [id] to [to], through a temporary file so a broken
  /// download never leaves half a file.
  Future<void> download(String id, File to) async {
    final res = await _c.send(
      http.Request('GET', _api('/drive/v3/files/$id', {'alt': 'media'}))..headers.addAll(_auth),
    );
    if (res.statusCode != 200) {
      await res.stream.drain<void>();
      throw DriveError(res.statusCode, 'download');
    }
    await to.parent.create(recursive: true);
    final tmp = File('${to.path}.part');
    final sink = tmp.openWrite();
    await res.stream.pipe(sink);
    await tmp.rename(to.path);
  }
}

class DriveFile {
  const DriveFile(this.id, this.name, this.isFolder, this.size, this.tags);
  final String id;
  final String name;
  final bool isFolder;
  final int size;
  final Map<String, String> tags;

  factory DriveFile.fromJson(Map<String, dynamic> j) => DriveFile(
        j['id'] as String,
        j['name'] as String? ?? '',
        j['mimeType'] == DriveApi.folderType,
        int.tryParse('${j['size'] ?? ''}') ?? 0,
        {
          for (final e in ((j['appProperties'] as Map?) ?? const {}).entries)
            '${e.key}': '${e.value}',
        },
      );
}

class DriveError implements Exception {
  const DriveError(this.status, this.what, {this.full = false});
  final int status;
  final String what;

  /// The user's Drive has no space left.
  final bool full;

  /// The sign-in has lapsed or was taken back.
  bool get needsSignIn => status == 401;

  @override
  String toString() => 'Drive $what: $status';
}
