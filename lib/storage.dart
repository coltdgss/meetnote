import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Keeps every meeting as a folder holding meeting.json and the audio file.
class MeetingStore {
  MeetingStore._();
  static final MeetingStore instance = MeetingStore._();

  Directory? _root;

  Future<Directory> root() async {
    if (_root != null) return _root!;
    final docs = await getApplicationDocumentsDirectory();
    _root = Directory('${docs.path}/meetings');
    await _root!.create(recursive: true);
    return _root!;
  }

  Future<Directory> dirFor(String id) async {
    final d = Directory('${(await root()).path}/$id');
    await d.create(recursive: true);
    return d;
  }

  Future<String> audioPath(Meeting m) async =>
      '${(await dirFor(m.id)).path}/${m.audioFile}';

  String newId() => DateTime.now().millisecondsSinceEpoch.toString();

  Future<void> save(Meeting m) async {
    final d = await dirFor(m.id);
    final f = File('${d.path}/meeting.json');
    final tmp = File('${d.path}/meeting.json.tmp');
    await tmp.writeAsString(jsonEncode(m.toJson()));
    await tmp.rename(f.path);
  }

  Future<List<Meeting>> list() async {
    final r = await root();
    final out = <Meeting>[];
    await for (final e in r.list()) {
      if (e is! Directory) continue;
      final f = File('${e.path}/meeting.json');
      if (!await f.exists()) continue;
      try {
        out.add(
          Meeting.fromJson(
            jsonDecode(await f.readAsString()) as Map<String, dynamic>,
          ),
        );
      } catch (_) {
        // Skip a damaged file rather than hiding every meeting.
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  Future<Meeting?> load(String id) async {
    final f = File('${(await dirFor(id)).path}/meeting.json');
    if (!await f.exists()) return null;
    return Meeting.fromJson(
      jsonDecode(await f.readAsString()) as Map<String, dynamic>,
    );
  }

  Future<void> delete(String id) async {
    final d = Directory('${(await root()).path}/$id');
    if (await d.exists()) await d.delete(recursive: true);
  }
}
