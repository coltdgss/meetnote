import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'platform.dart';
import 'services/safe_file.dart';

/// Keeps every meeting as a folder holding meeting.json and the audio file.
class MeetingStore {
  MeetingStore._();
  static final MeetingStore instance = MeetingStore._();

  Directory? _root;

  /// Keeps meetings in [dir] instead of the documents folder (tests).
  @visibleForTesting
  void useRoot(Directory dir) {
    _root = dir;
    _cache.clear();
  }

  Future<Directory> root() async {
    if (_root != null) return _root!;
    final docs = await appDocumentsDir();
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

  /// Meetings deleted in this session. A pipeline still running for one of
  /// them must not write it back.
  final Set<String> _deleted = {};

  String newId() => DateTime.now().millisecondsSinceEpoch.toString();

  /// Meetings read by [list], with the size and time of the file they
  /// came from, so the next list reads only files that changed. The list is
  /// read again on every processing step, which with hundreds of meetings
  /// meant decoding every transcript each time.
  final Map<String, ({DateTime modified, int size, Meeting meeting})> _cache =
      {};

  Future<void> save(Meeting m) async {
    if (_deleted.contains(m.id)) return;
    _cache.remove(m.id);
    final d = await dirFor(m.id);
    // Through one queue per file, retried while Windows (OneDrive, an
    // antivirus, or the list reading it) holds the file.
    await writeFileSafely(
      File('${d.path}/meeting.json'),
      jsonEncode(m.toJson()),
    );
  }

  Future<List<Meeting>> list() async {
    final r = await root();
    final out = <Meeting>[];
    await for (final e in r.list()) {
      if (e is! Directory) continue;
      final f = File('${e.path}/meeting.json');
      final stat = await f.stat();
      if (stat.type == FileSystemEntityType.notFound) continue;
      final id = e.uri.pathSegments.where((p) => p.isNotEmpty).last;
      final hit = _cache[id];
      if (hit != null &&
          hit.modified == stat.modified &&
          hit.size == stat.size) {
        out.add(hit.meeting);
        continue;
      }
      try {
        final m = Meeting.fromJson(
          jsonDecode(await readFileSafely(f)) as Map<String, dynamic>,
        );
        _cache[id] = (modified: stat.modified, size: stat.size, meeting: m);
        out.add(m);
      } catch (_) {
        // Skip a damaged file rather than hiding every meeting.
      }
    }
    // Forget meetings whose folder is gone (deleted, or replaced by a sync).
    final ids = {for (final m in out) m.id};
    _cache.removeWhere((k, v) => !ids.contains(v.meeting.id));
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  /// Meetings being processed, by id. While one is processed everyone who
  /// loads it gets the pipeline's own object, so an edit made on screen
  /// (a speaker name, a line, the title) goes into the pipeline's next save
  /// instead of being written over by it.
  final Map<String, Meeting> _live = {};

  void hold(Meeting m) => _live[m.id] = m;
  void release(String id) => _live.remove(id);

  Future<Meeting?> load(String id) async {
    final live = _live[id];
    if (live != null) return live;
    final f = File('${(await dirFor(id)).path}/meeting.json');
    if (!await f.exists()) return null;
    return Meeting.fromJson(
      jsonDecode(await readFileSafely(f)) as Map<String, dynamic>,
    );
  }

  Future<void> delete(String id) async {
    _deleted.add(id);
    _live.remove(id);
    _cache.remove(id);
    final d = Directory('${(await root()).path}/$id');
    if (await d.exists()) await d.delete(recursive: true);
  }
}

/// A safe, lowercase file extension for an imported audio file name, or
/// m4a when the name has none (the name may contain anything).
String audioExtension(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'm4a';
}

/// Space the meetings take on this device, in bytes: everything, and the
/// audio files alone.
Future<({int total, int audio})> meetingsUsage(Directory root) async {
  var total = 0, audio = 0;
  if (!await root.exists()) return (total: 0, audio: 0);
  await for (final e in root.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final n = await e.length();
    total += n;
    final name = e.path.split(RegExp(r'[\\/]')).last;
    if (name.startsWith('audio.')) audio += n;
  }
  return (total: total, audio: audio);
}
