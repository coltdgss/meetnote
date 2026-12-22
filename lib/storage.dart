import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'platform.dart';
import 'services/safe_file.dart';

/// Days a deleted meeting stays in the trash before it is removed for good.
const trashDays = 30;

/// A deleted meeting waiting in the trash.
class TrashEntry {
  const TrashEntry({
    required this.id,
    required this.deletedAt,
    required this.bySync,
    required this.meeting,
    required this.bytes,
    required this.hasAudio,
  });
  final String id;
  final DateTime deletedAt;

  /// Deleted on another device, and here because of that.
  final bool bySync;

  /// Null when its meeting.json cannot be read.
  final Meeting? meeting;
  final int bytes;

  /// Whether the recording is in the trash too. It is not when it had been
  /// moved to Drive to free space.
  final bool hasAudio;

  /// Whole days left before it is removed, at least 1 until it is due.
  int daysLeft(DateTime now) {
    final left = const Duration(days: trashDays) - now.difference(deletedAt);
    return left <= Duration.zero ? 0 : (left.inMinutes / 1440).ceil();
  }
}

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

  /// A deleted meeting is back (restored from a backup or by a sync): it is
  /// saved again like any other.
  void restored(String id) => _deleted.remove(id);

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
    final conflicted = <String>{};
    await for (final e in r.list()) {
      if (e is! Directory) continue;
      final f = File('${e.path}/meeting.json');
      if (await _conflictFile(e).exists()) {
        conflicted.add(e.uri.pathSegments.where((p) => p.isNotEmpty).last);
      }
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
    conflicts
      ..clear()
      ..addAll(conflicted);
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

  /// Ids of meetings edited on this phone and on another one, whose other
  /// copy (meeting.json.conflict, left by Drive sync) waits for the user to
  /// choose. Kept from the last [list].
  final Set<String> conflicts = {};

  File _conflictFile(Directory d) => File('${d.path}/meeting.json.conflict');

  /// Ids of meetings with another phone's copy waiting, read from disk.
  Future<Set<String>> conflictIds() async {
    final r = await root();
    final out = <String>{};
    await for (final e in r.list()) {
      if (e is! Directory) continue;
      if (await _conflictFile(e).exists()) {
        out.add(e.uri.pathSegments.where((p) => p.isNotEmpty).last);
      }
    }
    conflicts
      ..clear()
      ..addAll(out);
    return out;
  }

  /// The other phone's copy of a meeting edited on both, if one waits.
  Future<Meeting?> otherCopy(String id) async {
    final f = _conflictFile(await dirFor(id));
    if (!await f.exists()) return null;
    try {
      return Meeting.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  /// Ends the choice between the two copies of a meeting: [keepMine] keeps
  /// this phone's, otherwise the other phone's replaces it. Either way the
  /// kept copy is saved anew, so the next sync sends it to Drive. Not while
  /// the meeting is processed: the pipeline would save its own copy over it.
  Future<void> resolveConflict(String id, {required bool keepMine}) async {
    final d = await dirFor(id);
    final f = _conflictFile(d);
    final mine = await load(id);
    final theirs = keepMine ? null : await otherCopy(id);
    final kept = theirs ?? mine;
    if (kept != null) await save(kept);
    if (await f.exists()) await f.delete();
    conflicts.remove(id);
  }

  /// Where deleted meetings wait: a hidden folder beside the meetings, so
  /// it moves with the data folder and is never synced or backed up.
  Future<Directory> _trashRoot() async =>
      Directory('${(await root()).path}/.trash');

  static const _trashInfo = 'trash.json';

  static String _nameOf(FileSystemEntity e) =>
      e.uri.pathSegments.where((p) => p.isNotEmpty).last;

  /// Moves a meeting with its recording to the trash, where it stays
  /// [trashDays] days. [bySync]: it was deleted on another device. On
  /// failure the meeting is still in the list and the error is thrown.
  Future<void> trash(String id, {bool bySync = false, DateTime? at}) async {
    final from = Directory('${(await root()).path}/$id');
    _deleted.add(id);
    _live.remove(id);
    _cache.remove(id);
    try {
      // After a save still being written.
      await withFileLock('${from.path}/meeting.json', () async {
        if (!await from.exists()) return;
        final to = Directory('${(await _trashRoot()).path}/$id');
        await to.parent.create(recursive: true);
        // An older copy, from before the meeting came back once.
        if (await to.exists()) await to.delete(recursive: true);
        await _moveDir(from, to);
        await File('${to.path}/$_trashInfo').writeAsString(
          jsonEncode({
            'deletedAt': (at ?? DateTime.now()).toUtc().toIso8601String(),
            if (bySync) 'bySync': true,
          }),
          flush: true,
        );
      });
    } catch (_) {
      _deleted.remove(id);
      rethrow;
    }
  }

  /// Renames a folder. Windows refuses while a file in it is open (a player
  /// or an antivirus): then it is tried again, and at last copied. [to]
  /// appears only once complete.
  Future<void> _moveDir(Directory from, Directory to) async {
    for (final wait in const [100, 300, 800, 0]) {
      try {
        await from.rename(to.path);
        return;
      } on FileSystemException {
        if (wait > 0) await Future.delayed(Duration(milliseconds: wait));
      }
    }
    final part = Directory('${to.path}.part');
    if (await part.exists()) await part.delete(recursive: true);
    await part.create(recursive: true);
    await for (final e in from.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final dest = File(
        '${part.path}/${e.path.substring(from.path.length + 1)}',
      );
      await dest.parent.create(recursive: true);
      await e.copy(dest.path);
      await dest.setLastModified(await e.lastModified());
    }
    await part.rename(to.path);
    // Without meeting.json it is no longer a meeting; a file still held is
    // removed by [tidyTrash] later.
    final json = File('${from.path}/meeting.json');
    try {
      if (await json.exists()) await json.delete();
    } catch (_) {
      await to.delete(recursive: true);
      rethrow;
    }
    try {
      await from.delete(recursive: true);
    } catch (e) {
      debugPrint('left for later: ${from.path}: $e');
    }
  }

  /// Ids in the trash, and whether another device's deletion put them there.
  Future<Map<String, bool>> trashedIds() async {
    final r = await _trashRoot();
    if (!await r.exists()) return {};
    return {
      await for (final e in r.list())
        if (e is Directory && !e.path.endsWith('.part'))
          _nameOf(e): (await _trashInfoOf(e)).bySync,
    };
  }

  Future<({DateTime at, bool bySync})> _trashInfoOf(Directory d) async {
    final f = File('${d.path}/$_trashInfo');
    try {
      final j = jsonDecode(await f.readAsString()) as Map;
      return (
        at: DateTime.parse('${j['deletedAt']}'),
        bySync: j['bySync'] == true,
      );
    } catch (_) {
      // Cut off while being moved here: its days count from now.
      final now = DateTime.now().toUtc();
      try {
        await f.writeAsString(jsonEncode({'deletedAt': now.toIso8601String()}));
      } catch (_) {}
      return (at: now, bySync: false);
    }
  }

  /// Everything in the trash, last deleted first. A meeting that is also in
  /// the list (it came back by a sync or a backup) is left out.
  Future<List<TrashEntry>> trashed() async {
    final r = await _trashRoot();
    if (!await r.exists()) return [];
    final out = <TrashEntry>[];
    await for (final d in r.list()) {
      if (d is! Directory || d.path.endsWith('.part')) continue;
      final id = _nameOf(d);
      if (await _isLive(id)) continue;
      final info = await _trashInfoOf(d);
      Meeting? m;
      try {
        m = Meeting.fromJson(
          jsonDecode(await File('${d.path}/meeting.json').readAsString())
              as Map<String, dynamic>,
        );
      } catch (_) {}
      var bytes = 0;
      await for (final f in d.list(recursive: true, followLinks: false)) {
        if (f is File) bytes += await f.length();
      }
      out.add(
        TrashEntry(
          id: id,
          deletedAt: info.at,
          bySync: info.bySync,
          meeting: m,
          bytes: bytes,
          hasAudio:
              m != null && await File('${d.path}/${m.audioFile}').exists(),
        ),
      );
    }
    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  Future<bool> _isLive(String id) async =>
      File('${(await root()).path}/$id/meeting.json').exists();

  /// Puts a meeting back in the list. False when it is not in the trash.
  Future<bool> restoreFromTrash(String id) async {
    final from = Directory('${(await _trashRoot()).path}/$id');
    if (!await from.exists()) return false;
    restored(id);
    if (await _isLive(id)) {
      await _rejoin(id, from);
      return true;
    }
    final to = Directory('${(await root()).path}/$id');
    // Empty, or a leftover of a move that Windows held up.
    if (await to.exists()) await to.delete(recursive: true);
    final info = File('${from.path}/$_trashInfo');
    if (await info.exists()) await info.delete();
    await _moveDir(from, to);
    // Counts as an edit made now: a sync that already knows of the deletion
    // sends the meeting to Drive again instead of deleting it once more.
    final json = File('${to.path}/meeting.json');
    if (await json.exists()) await json.setLastModified(DateTime.now());
    _cache.remove(id);
    return true;
  }

  /// The meeting is back in the list by itself: takes its recording from
  /// the trash if it came without one, and drops the trashed copy.
  Future<void> _rejoin(String id, Directory trashed) async {
    final d = '${(await root()).path}/$id';
    try {
      final m = await load(id);
      if (m == null) return;
      final here = File('$d/${m.audioFile}');
      final kept = File('${trashed.path}/${m.audioFile}');
      if (!await here.exists() && await kept.exists()) {
        await kept.rename(here.path);
      }
      await trashed.delete(recursive: true);
    } catch (e) {
      debugPrint('trash: $id not joined: $e');
    }
  }

  /// Removes a meeting in the trash for good.
  Future<void> deleteFromTrash(String id) async {
    final d = Directory('${(await _trashRoot()).path}/$id');
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Removes what has been in the trash for [trashDays] days.
  Future<int> purgeTrash({DateTime? now}) async {
    var n = 0;
    final r = await _trashRoot();
    if (!await r.exists()) return 0;
    await for (final d in r.list()) {
      if (d is! Directory || d.path.endsWith('.part')) continue;
      final age = (now ?? DateTime.now()).difference(
        (await _trashInfoOf(d)).at,
      );
      if (age < const Duration(days: trashDays)) continue;
      try {
        await d.delete(recursive: true);
        n++;
      } catch (e) {
        debugPrint('trash: ${d.path} not removed: $e');
      }
    }
    return n;
  }

  /// [purgeTrash], and settles meetings that are in both places. Not while a
  /// sync runs: a meeting it is downloading looks like a leftover.
  Future<void> tidyTrash() async {
    for (final id in (await trashedIds()).keys) {
      final d = Directory('${(await _trashRoot()).path}/$id');
      if (await _isLive(id)) {
        await _rejoin(id, d);
        continue;
      }
      // Files Windows held when the meeting was moved.
      final left = Directory('${(await root()).path}/$id');
      if (await left.exists()) {
        try {
          await left.delete(recursive: true);
        } catch (_) {}
      }
    }
    await purgeTrash();
  }

  /// Deletes for good, for what was never a meeting (a failed start or
  /// import). A meeting the user deletes goes to the [trash].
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
