/// A small Google Drive v3 REST client: just what backup needs. Uses the
/// http package the app already has, so it can be tested with a mock client.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const driveFolderMime = 'application/vnd.google-apps.folder';

class DriveFile {
  DriveFile({
    required this.id,
    required this.name,
    required this.mimeType,
    this.parents = const [],
    this.modifiedTime,
    this.size = 0,
    this.appProperties = const {},
  });

  final String id;
  final String name;
  final String mimeType;
  final List<String> parents;
  final String? modifiedTime;
  final int size;
  final Map<String, String> appProperties;

  bool get isFolder => mimeType == driveFolderMime;

  /// Path relative to the app's data folder, set by this app.
  String? get path => appProperties['path'];

  factory DriveFile.fromJson(Map<String, dynamic> j) => DriveFile(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    mimeType: '${j['mimeType'] ?? ''}',
    parents: [for (final p in (j['parents'] as List?) ?? const []) '$p'],
    modifiedTime: j['modifiedTime'] as String?,
    size: int.tryParse('${j['size'] ?? 0}') ?? 0,
    appProperties: {
      for (final e in ((j['appProperties'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
  );
}

class DriveException implements Exception {
  DriveException(this.status, this.body);
  final int status;
  final String body;

  @override
  String toString() => 'Google Drive (HTTP $status): $body';
}

/// [token] returns a valid access token; [refresh] is called after a 401 and
/// should return a new one (or null to give up).
class DriveClient {
  DriveClient({
    required this.token,
    this.refresh,
    required this.hidden,
    http.Client? client,
  }) : _http = client ?? http.Client();

  final Future<String> Function() token;
  final Future<String?> Function()? refresh;

  /// Keep files in the hidden app data folder instead of a visible folder.
  final bool hidden;
  final http.Client _http;

  static const _api = 'https://www.googleapis.com/drive/v3';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3';
  static const _fields =
      'id,name,mimeType,parents,modifiedTime,size,appProperties';

  String get spaces => hidden ? 'appDataFolder' : 'drive';

  Future<http.Response> _send(
    Future<http.BaseRequest> Function(String token) build,
  ) async {
    var tok = await token();
    for (var attempt = 0; ; attempt++) {
      final res = await http.Response.fromStream(
        await _http.send(await build(tok)),
      );
      if (res.statusCode == 401 && attempt == 0 && refresh != null) {
        final next = await refresh!();
        if (next != null) {
          tok = next;
          continue;
        }
      }
      // Rate limits and server hiccups: wait and try again a few times.
      if ((res.statusCode == 429 || res.statusCode >= 500) && attempt < 3) {
        await Future.delayed(Duration(seconds: 2 << attempt));
        continue;
      }
      if (res.statusCode >= 400) {
        throw DriveException(res.statusCode, res.body);
      }
      return res;
    }
  }

  http.Request _req(String method, String url, String tok, {Object? json}) {
    final r = http.Request(method, Uri.parse(url))
      ..headers['Authorization'] = 'Bearer $tok';
    if (json != null) {
      r.headers['Content-Type'] = 'application/json; charset=UTF-8';
      r.body = jsonEncode(json);
    }
    return r;
  }

  /// The signed-in account's email address.
  Future<String> email() async {
    final res = await _send(
      (tok) async => _req('GET', '$_api/about?fields=user(emailAddress)', tok),
    );
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return '${(j['user'] as Map?)?['emailAddress'] ?? ''}';
  }

  /// Every file and folder this app made in the chosen space.
  Future<List<DriveFile>> listAll() async {
    final out = <DriveFile>[];
    String? page;
    do {
      final q = Uri.encodeQueryComponent(
        "trashed=false and appProperties has { key='mn' and value='1' }",
      );
      final url =
          '$_api/files?q=$q&spaces=$spaces&pageSize=1000'
          '&fields=nextPageToken,files($_fields)'
          '${page == null ? '' : '&pageToken=${Uri.encodeQueryComponent(page)}'}';
      final res = await _send((tok) async => _req('GET', url, tok));
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      for (final f in (j['files'] as List?) ?? const []) {
        out.add(DriveFile.fromJson(Map<String, dynamic>.from(f as Map)));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  Future<DriveFile> createFolder(
    String name, {
    String? parent,
    Map<String, String> props = const {},
  }) async {
    final res = await _send(
      (tok) async => _req(
        'POST',
        '$_api/files?fields=$_fields',
        tok,
        json: {
          'name': name,
          'mimeType': driveFolderMime,
          'parents': [parent ?? (hidden ? 'appDataFolder' : 'root')],
          'appProperties': {'mn': '1', ...props},
        },
      ),
    );
    return DriveFile.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Uploads [file] as a new Drive file (when [id] is null) or as a new
  /// version of file [id]. Resumable upload, so large audio works.
  Future<DriveFile> upload(
    File file, {
    String? id,
    required String name,
    required String parent,
    required Map<String, String> props,
  }) async {
    final length = await file.length();
    final meta = <String, dynamic>{
      'name': name,
      'appProperties': {'mn': '1', ...props},
      if (id == null) 'parents': [parent],
    };
    final start = await _send(
      (tok) async =>
          _req(
              id == null ? 'POST' : 'PATCH',
              id == null
                  ? '$_upload/files?uploadType=resumable&fields=$_fields'
                  : '$_upload/files/$id?uploadType=resumable&fields=$_fields',
              tok,
              json: meta,
            )
            ..headers['X-Upload-Content-Type'] = 'application/octet-stream'
            ..headers['X-Upload-Content-Length'] = '$length',
    );
    final location = start.headers['location'];
    if (location == null) {
      throw DriveException(start.statusCode, 'no upload URL');
    }
    final res = await _send((tok) async {
      final r = http.StreamedRequest('PUT', Uri.parse(location))
        ..headers['Authorization'] = 'Bearer $tok'
        ..headers['Content-Type'] = 'application/octet-stream'
        ..contentLength = length;
      file.openRead().listen(
        r.sink.add,
        onError: r.sink.addError,
        onDone: r.sink.close,
        cancelOnError: true,
      );
      return r;
    });
    return DriveFile.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Downloads file [id] into [to], through a temporary file so a cut
  /// connection never leaves half a file behind.
  Future<void> download(String id, File to) async {
    final tok = await token();
    var res = await _http.send(_req('GET', '$_api/files/$id?alt=media', tok));
    if (res.statusCode == 401 && refresh != null) {
      final next = await refresh!();
      if (next != null) {
        res = await _http.send(_req('GET', '$_api/files/$id?alt=media', next));
      }
    }
    if (res.statusCode >= 400) {
      throw DriveException(res.statusCode, await res.stream.bytesToString());
    }
    await to.parent.create(recursive: true);
    final tmp = File('${to.path}.part');
    final sink = tmp.openWrite();
    await res.stream.pipe(sink);
    await tmp.rename(to.path);
  }

  /// Moves a file to the Drive trash (kept 30 days). Files in the hidden
  /// app folder cannot be trashed, so they are deleted.
  Future<void> remove(String id) async {
    await _send(
      (tok) async => hidden
          ? _req('DELETE', '$_api/files/$id', tok)
          : _req('PATCH', '$_api/files/$id', tok, json: {'trashed': true}),
    );
  }
}
