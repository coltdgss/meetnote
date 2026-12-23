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
