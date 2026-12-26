/// Meeting preparations saved ahead of time: drafts for an upcoming meeting
/// and templates for meetings that repeat. Kept in documents/prep/preps.json
/// so a Drive sync or backup carries them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../platform.dart';
import 'safe_file.dart';

class PrepStore extends ChangeNotifier {
  PrepStore._();
  static final PrepStore instance = PrepStore._();

  /// Where [preps] are kept, inside the app's data folder.
  static const syncPath = 'prep/preps.json';

  List<MeetingPrep> preps = [];
  bool _loaded = false;

  /// The file is there but could not be opened, so [preps] is not what it
  /// holds: it is read again next time, and never saved over.
  bool _unread = false;

  /// Replaced in tests.
  @visibleForTesting
  Future<Directory> Function()? dirOverride;

  Future<File> _file([String name = 'preps.json']) async {
    final base = dirOverride != null
        ? await dirOverride!()
        : Directory('${(await appDocumentsDir()).path}/prep');
    await base.create(recursive: true);
    return File('${base.path}/$name');
  }

  /// The preparation being typed, kept every few seconds so nothing is lost
  /// if the app is closed or killed in the middle.
  Future<void> saveDraft(MeetingPrep p) async {
    final c = p.copy()..updatedAt = DateTime.now();
    await writeFileSafely(await _file('draft.json'), jsonEncode(c.toJson()));
  }

  /// The draft left by a preparation that was not finished, if any.
  Future<MeetingPrep?> loadDraft() async {
    final f = await _file('draft.json');
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await readFileSafely(f));
      return j is Map ? MeetingPrep.fromJson(j) : null;
    } catch (e) {
      debugPrint('prep draft unreadable: $e');
      return null;
    }
  }

  Future<void> clearDraft() async {
    final f = await _file('draft.json');
    if (await f.exists()) await f.delete();
  }

  Future<List<MeetingPrep>> load() async {
    if (_loaded) return preps;
    final f = await _file();
    if (await f.exists()) {
      try {
        preps = [
          for (final p in jsonDecode(await readFileSafely(f)) as List)
            if (p is Map) MeetingPrep.fromJson(p),
        ];
      } on FileSystemException catch (e) {
        debugPrint('preps.json cannot be opened: $e');
        _unread = true;
        return preps;
      } catch (e) {
        debugPrint('preps.json unreadable: $e');
        await keepDamagedCopy(f);
      }
    } else {
      preps = [];
    }
    _loaded = true;
    _unread = false;
    return preps;
  }

  /// Reads the file again on next use, e.g. after a sync replaced it.
  Future<void> reload() async {
    _loaded = false;
    await load();
    notifyListeners();
  }

  /// Saves [p] (a copy), newest first. Gives it an id when it has none.
  Future<MeetingPrep> save(MeetingPrep p) async {
    await load();
    final c = p.copy()..updatedAt = DateTime.now();
    if (c.id.isEmpty) c.id = 'p${DateTime.now().microsecondsSinceEpoch}';
    preps
      ..removeWhere((x) => x.id == c.id)
      ..insert(0, c);
    await _write();
    return c;
  }

  /// Marks the scheduled meeting [id] as recorded, so it no longer shows
  /// as coming up. The preparation stays, to be used again.
  Future<void> markUsed(String id, [DateTime? at]) async {
    await load();
    final p = preps.where((x) => x.id == id).firstOrNull;
    if (p == null) return;
    p.usedAt = at ?? DateTime.now();
    await _write();
  }

  Future<void> delete(String id) async {
    await load();
    preps.removeWhere((x) => x.id == id);
    await _write();
  }

  Future<void> _write() async {
    if (_unread) throw const FileSystemException('not read yet', 'preps.json');
    await writeFileSafely(
      await _file(),
      jsonEncode([for (final p in preps) p.toJson()]),
    );
    notifyListeners();
  }
}

/// The preparations of two devices, as JSON. One changed on both keeps the
/// later version, and one recorded on either counts as recorded.
///
/// [base] is what both held after the last sync, when known: one that a side
/// no longer has was deleted there, and stays deleted unless the other side
/// changed it since. Without it everything is kept.
List<dynamic> mergePreps(
  List<dynamic> mine,
  List<dynamic> theirs, {
  List<dynamic>? base,
}) {
  Map<String, Map> byId(List<dynamic>? l) => {
    for (final p in l ?? const [])
      if (p is Map) '${p['id']}': p,
  };
  DateTime at(Map p, String k) =>
      DateTime.tryParse('${p[k] ?? ''}') ?? DateTime(1970);
  final a = byId(mine), b = byId(theirs), was = byId(base);
  final out = <Map>[];
  for (final id in {...a.keys, ...b.keys}) {
    final x = a[id], y = b[id], old = was[id];
    if (x == null || y == null) {
      final left = (x ?? y)!;
      if (old == null || at(left, 'updatedAt').isAfter(at(old, 'updatedAt'))) {
        out.add(left);
      }
      continue;
    }
    final newer = at(y, 'updatedAt').isAfter(at(x, 'updatedAt')) ? y : x;
    final other = identical(newer, x) ? y : x;
    // Recorded on the other device since this version was written. An
    // earlier recording says nothing about a meeting set for a new time.
    final used = at(other, 'usedAt').isAfter(at(newer, 'updatedAt'));
    out.add(
      newer['usedAt'] == null && used
          ? {...newer, 'usedAt': other['usedAt']}
          : newer,
    );
  }
  // Newest first, as the app keeps them.
  return out..sort((x, y) => at(y, 'updatedAt').compareTo(at(x, 'updatedAt')));
}

/// To-dos of [m]'s report, as lines for the next meeting's preparation.
List<String> carryOverFrom(Meeting m) {
  final items = (m.analysis?['action_items'] as List?) ?? const [];
  return [
    for (final a in items)
      if (a is Map &&
          a['done'] != true &&
          '${a['task'] ?? ''}'.trim().isNotEmpty)
        [
          '${a['task']}'.trim(),
          if ('${a['owner'] ?? ''}'.trim().isNotEmpty) '${a['owner']}'.trim(),
          if ('${a['due'] ?? ''}'.trim().isNotEmpty) '${a['due']}'.trim(),
        ].join(' · '),
  ];
}
