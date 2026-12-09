/// Undo for the user's edits to a meeting: a copy of the meeting is kept
/// before each change, so the latest changes can be taken back one by one.
library;

import 'dart:convert';

import '../models.dart';

class EditHistory {
  EditHistory({this.limit = 30});

  /// How many steps are kept; older ones are dropped.
  final int limit;

  final List<({String label, String json})> _steps = [];

  bool get canUndo => _steps.isNotEmpty;

  /// What the next undo takes back, e.g. "Delete line".
  String? get lastLabel => _steps.isEmpty ? null : _steps.last.label;

  int get length => _steps.length;

  /// Keeps a copy of [m] as it is now, before a change called [label].
  void record(Meeting m, String label) {
    _steps.add((label: label, json: jsonEncode(m.toJson())));
    if (_steps.length > limit) _steps.removeAt(0);
  }

  /// Drops the latest copy, for a change that was cancelled after all.
  void discardLast() {
    if (_steps.isNotEmpty) _steps.removeLast();
  }

  /// The meeting as it was before the latest change, or null.
  Meeting? undo() {
    if (_steps.isEmpty) return null;
    final s = _steps.removeLast();
    return Meeting.fromJson(jsonDecode(s.json) as Map<String, dynamic>);
  }

  void clear() => _steps.clear();
}
