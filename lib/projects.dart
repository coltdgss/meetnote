/// Projects: a tree of folders (at most [ProjectStore.maxDepth] levels) that
/// meetings are filed into.
///
/// Kept in projects.json next to the meetings folder, apart from each
/// meeting.json, so that moving a meeting never races with a pipeline that
/// is still writing that meeting.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'platform.dart';
import 'services/safe_file.dart';

class Project {
  Project({
    required this.id,
    required this.name,
    this.parentId,
    required this.updatedAt,
    this.deleted = false,
    this.order,
  });

  final String id;
  String name;
  String? parentId;

  /// Last change, used to merge copies from two phones.
  DateTime updatedAt;

  /// Kept as a marker so a deletion also reaches the other phone.
  bool deleted;

  /// Place among its siblings, set by dragging; null: by name after those
  /// placed by hand.
  int? order;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (parentId != null) 'parent': parentId,
    'at': updatedAt.toUtc().toIso8601String(),
    if (deleted) 'deleted': true,
    if (order != null) 'order': order,
  };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    parentId: j['parent'] as String?,
    updatedAt: DateTime.tryParse('${j['at']}') ?? DateTime(2000),
    deleted: j['deleted'] == true,
    order: (j['order'] as num?)?.toInt(),
  );
}

/// Which project a meeting is in (null: not filed), and when it was set.
class Assignment {
  Assignment(this.projectId, this.at);
  final String? projectId;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'p': projectId,
    'at': at.toUtc().toIso8601String(),
  };

  factory Assignment.fromJson(Map<String, dynamic> j) => Assignment(
    j['p'] as String?,
    DateTime.tryParse('${j['at']}') ?? DateTime(2000),
  );
}

/// The project tree and which meeting is in which project. Pure data, so it
/// can be tested and merged without files.
class ProjectTree {
  ProjectTree({Map<String, Project>? projects, Map<String, Assignment>? assign})
    : projects = projects ?? {},
      assign = assign ?? {};

  final Map<String, Project> projects;
  final Map<String, Assignment> assign;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'projects': [for (final p in projects.values) p.toJson()],
    'assign': {for (final e in assign.entries) e.key: e.value.toJson()},
  };

  factory ProjectTree.fromJson(Map<String, dynamic> j) => ProjectTree(
    projects: {
      for (final p in (j['projects'] as List?) ?? const [])
        if (p is Map) '${p['id']}': Project.fromJson(Map.from(p)),
    },
    assign: {
      for (final e in ((j['assign'] as Map?) ?? const {}).entries)
        if (e.value is Map) '${e.key}': Assignment.fromJson(Map.from(e.value)),
    },
  );

  /// Takes the newer side of every project and assignment.
  static ProjectTree merge(ProjectTree a, ProjectTree b) {
    final out = ProjectTree();
    for (final p in [...a.projects.values, ...b.projects.values]) {
      final cur = out.projects[p.id];
      if (cur == null || p.updatedAt.isAfter(cur.updatedAt)) {
        out.projects[p.id] = Project.fromJson(p.toJson());
      }
    }
    for (final src in [a.assign, b.assign]) {
      for (final e in src.entries) {
        final cur = out.assign[e.key];
        if (cur == null || e.value.at.isAfter(cur.at)) {
          out.assign[e.key] = e.value;
        }
      }
    }
    out._repair();
    return out;
  }

  /// Live (not deleted) project by id.
  Project? get(String? id) {
    final p = projects[id];
    return p == null || p.deleted ? null : p;
  }

  /// Live sub-projects of [parentId] (null: top level): in the order the
  /// user dragged them to, the others after them by name.
  List<Project> children(String? parentId) =>
      projects.values
          .where((p) => !p.deleted && p.parentId == parentId)
          .toList()
        ..sort((a, b) {
          final o = (a.order ?? 1 << 30).compareTo(b.order ?? 1 << 30);
          return o != 0
              ? o
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

  /// Every live project, parents before their children, in display order.
  List<String> ordered([String? parent]) => [
    for (final p in children(parent)) ...[p.id, ...ordered(p.id)],
  ];

  /// 1 for a top-level project, 2 for its sub-project, and so on.
  int depth(String id) {
    var d = 0;
    String? cur = id;
    final seen = <String>{};
    while (cur != null && get(cur) != null && seen.add(cur)) {
      d++;
      cur = get(cur)!.parentId;
    }
    return d;
  }

  /// Levels below [id], counting [id] itself as 1.
  int height(String id) {
    final kids = children(id);
    if (kids.isEmpty) return 1;
    return 1 + kids.map((k) => height(k.id)).reduce((a, b) => a > b ? a : b);
  }

  /// Top-level project first, [id] last.
  List<Project> path(String? id) {
    final out = <Project>[];
    String? cur = id;
    final seen = <String>{};
    while (cur != null && get(cur) != null && seen.add(cur)) {
      out.insert(0, get(cur)!);
      cur = get(cur)!.parentId;
    }
    return out;
  }

  String pathLabel(String? id) => path(id).map((p) => p.name).join(' › ');

  /// [id] and every project below it.
  Set<String> subtree(String id) {
    final out = <String>{id};
    for (final k in children(id)) {
      out.addAll(subtree(k.id));
    }
    return out;
  }

  /// The project a meeting is in, or null when it is not filed (or its
  /// project was deleted).
  String? projectOf(String meetingId) => get(assign[meetingId]?.projectId)?.id;

  bool canAddChild(String? parentId, int maxDepth) =>
      parentId == null || depth(parentId) < maxDepth;

  /// Whether [id] (with everything below it) may move under [newParent].
  bool canMove(String id, String? newParent, int maxDepth) {
    if (newParent == null) return height(id) <= maxDepth;
    if (subtree(id).contains(newParent)) return false;
    return depth(newParent) + height(id) <= maxDepth;
  }

  /// Fixes what a merge can leave behind: a parent that was deleted or a
  /// loop. Such projects move to the top level.
  void _repair() {
    for (final p in projects.values) {
      if (p.deleted || p.parentId == null) continue;
      final seen = <String>{p.id};
      String? cur = p.parentId;
      var broken = false;
      while (cur != null) {
        final q = get(cur);
        if (q == null || !seen.add(cur)) {
          broken = true;
          break;
        }
        cur = q.parentId;
      }
      if (broken) p.parentId = null;
    }
  }
}

/// Loads and saves the project tree; also remembers which project the home
/// screen shows, so new recordings land in it.
class ProjectStore extends ChangeNotifier {
  ProjectStore._();
  static final ProjectStore instance = ProjectStore._();

  /// Project › sub-project › sub-sub-project. Deeper trees are hard to use
  /// on a phone screen.
  static const maxDepth = 3;

  static const fileName = 'projects.json';

  ProjectTree tree = ProjectTree();
  bool _loaded = false;

  /// The file is there but could not be opened, so what is in memory is not
  /// what it holds.
  bool _unread = false;

  /// Project picked on the home screen (null: all meetings).
  String? current;

  /// Show only meetings that are not in any project.
  bool unfiledOnly = false;

  /// Overrides the folder in tests.
  @visibleForTesting
  Directory? dirOverride;

  Future<File> _file() async {
    final dir = dirOverride ?? await appDocumentsDir();
    return File('${dir.path}/$fileName');
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    final f = await _file();
    _unread = false;
    try {
      tree = await f.exists()
          ? ProjectTree.fromJson(
              jsonDecode(await readFileSafely(f)) as Map<String, dynamic>,
            )
          : ProjectTree();
    } on FileSystemException {
      // Held by another program: read again next time, and never saved over.
      tree = ProjectTree();
      _unread = true;
    } catch (_) {
      await keepDamagedCopy(f);
      tree = ProjectTree();
    }
    _loaded = !_unread;
    if (tree.get(current) == null) current = null;
    notifyListeners();
  }

  Future<void> _save() async {
    if (_unread) throw FileSystemException('not read yet', fileName);
    final f = await _file();
    await writeFileSafely(f, jsonEncode(tree.toJson()));
    notifyListeners();
  }

  String _newId() =>
      'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  /// Adds a project under [parentId]; null if it would be too deep.
  Future<Project?> create(String name, {String? parentId}) async {
    await load();
    final n = name.trim();
    if (n.isEmpty || !tree.canAddChild(parentId, maxDepth)) return null;
    final p = Project(
      id: _newId(),
      name: n,
      parentId: tree.get(parentId)?.id,
      updatedAt: DateTime.now(),
    );
    tree.projects[p.id] = p;
    await _save();
    return p;
  }

  Future<void> rename(String id, String name) async {
    final p = tree.get(id);
    if (p == null || name.trim().isEmpty) return;
    p
      ..name = name.trim()
      ..updatedAt = DateTime.now();
    await _save();
  }

  /// Puts the sub-projects of [parentId] in the order of [ids] (dragged by
  /// hand). Each one changed is dated, so the order reaches other phones.
  Future<void> reorder(String? parentId, List<String> ids) async {
    final now = DateTime.now();
    for (var i = 0; i < ids.length; i++) {
      final p = tree.get(ids[i]);
      if (p == null || p.parentId != parentId || p.order == i) continue;
      p
        ..order = i
        ..updatedAt = now;
    }
    await _save();
  }

  /// Moves a project with everything in it; false if it would be too deep.
  Future<bool> moveProject(String id, String? newParent) async {
    final p = tree.get(id);
    if (p == null || !tree.canMove(id, newParent, maxDepth)) return false;
    p
      ..parentId = newParent
      ..updatedAt = DateTime.now();
    await _save();
    return true;
  }

  /// Deletes a project. Its sub-projects and meetings move up to its parent,
  /// so no meeting is lost.
  Future<void> delete(String id) async {
    final p = tree.get(id);
    if (p == null) return;
    final now = DateTime.now();
    for (final k in tree.children(id)) {
      k
        ..parentId = p.parentId
        ..updatedAt = now;
    }
    for (final e in tree.assign.entries.toList()) {
      if (e.value.projectId == id) {
        tree.assign[e.key] = Assignment(p.parentId, now);
      }
    }
    p
      ..deleted = true
      ..updatedAt = now;
    if (current == id) current = p.parentId;
    await _save();
  }

  /// Files meetings into [projectId] (null: take them out of any project).
  Future<void> assign(Iterable<String> meetingIds, String? projectId) async {
    await load();
    final now = DateTime.now();
    for (final id in meetingIds) {
      tree.assign[id] = Assignment(tree.get(projectId)?.id, now);
    }
    await _save();
  }

  /// Forgets a deleted meeting.
  Future<void> forget(String meetingId) async {
    await load();
    if (tree.assign.remove(meetingId) != null) await _save();
  }

  void select(String? projectId, {bool unfiled = false}) {
    current = unfiled ? null : tree.get(projectId)?.id;
    unfiledOnly = unfiled;
    notifyListeners();
  }

  /// Meetings shown for the current choice: the project and its
  /// sub-projects, or only meetings not in any project.
  bool shows(String meetingId) {
    final p = tree.projectOf(meetingId);
    if (unfiledOnly) return p == null;
    if (current == null) return true;
    return p != null && tree.subtree(current!).contains(p);
  }

  /// Meetings in [projectId] and below, among [meetingIds].
  int count(String projectId, Iterable<String> meetingIds) {
    final ids = tree.subtree(projectId);
    return meetingIds.where((m) => ids.contains(tree.projectOf(m))).length;
  }
}
