/// Filters and order for long meeting lists: by time, status, people,
/// spoken language and project, newest / oldest / longest first.
library;

import 'models.dart';
import 'search.dart';

/// [manual]: the order the user dragged the meetings into.
enum MeetingSort { newest, oldest, longest, title, project, manual }

enum MeetingPeriod { all, days7, days30, days90, days365 }

enum StatusFilter { all, done, stale, pending }

const periodDays = {
  MeetingPeriod.days7: 7,
  MeetingPeriod.days30: 30,
  MeetingPeriod.days90: 90,
  MeetingPeriod.days365: 365,
};

/// Project filter value for meetings in no project.
const unfiledProject = '';

/// The names a meeting can be found by: named speakers and attendees.
Set<String> meetingPeople(Meeting m) => {
  for (final n in m.speakerNames.values)
    if (n.trim().isNotEmpty) n.trim(),
  for (final a in m.attendees)
    if (a.label.trim().isNotEmpty) a.label.trim(),
};

/// Every person in [meetings], most frequent first.
List<String> peopleIn(Iterable<Meeting> meetings) {
  final count = <String, int>{};
  for (final m in meetings) {
    for (final p in meetingPeople(m)) {
      count[p] = (count[p] ?? 0) + 1;
    }
  }
  return count.keys.toList()..sort((a, b) {
    final c = count[b]!.compareTo(count[a]!);
    return c != 0 ? c : a.toLowerCase().compareTo(b.toLowerCase());
  });
}

class MeetingFilter {
  MeetingSort sort = MeetingSort.newest;
  MeetingPeriod period = MeetingPeriod.all;
  StatusFilter status = StatusFilter.all;

  /// Meetings with any of these people; empty: everyone.
  Set<String> people = {};

  /// Spoken language code; null: every language.
  String? lang;

  /// Project id, [unfiledProject], or null for any project.
  String? project;

  /// How many filters narrow the list (the order is not one).
  int get active =>
      (period != MeetingPeriod.all ? 1 : 0) +
      (status != StatusFilter.all ? 1 : 0) +
      (people.isNotEmpty ? 1 : 0) +
      (lang != null ? 1 : 0) +
      (project != null ? 1 : 0);

  void clear() {
    period = MeetingPeriod.all;
    status = StatusFilter.all;
    people = {};
    lang = null;
    project = null;
  }

  static bool statusMatches(Meeting m, StatusFilter s) => switch (s) {
    StatusFilter.all => true,
    StatusFilter.done => m.status == MeetingStatus.done && !m.analysisStale,
    StatusFilter.stale => m.status == MeetingStatus.done && m.analysisStale,
    StatusFilter.pending => m.status != MeetingStatus.done,
  };

  bool matches(
    Meeting m, {
    required DateTime now,
    required String defaultLang,
    String? Function(String meetingId)? projectOf,
    Set<String> Function(String projectId)? subtree,
  }) {
    final days = periodDays[period];
    if (days != null &&
        m.createdAt.isBefore(now.subtract(Duration(days: days)))) {
      return false;
    }
    if (!statusMatches(m, status)) return false;
    if (people.isNotEmpty && !meetingPeople(m).any(people.contains)) {
      return false;
    }
    if (lang != null && (m.meetingLang ?? defaultLang) != lang) return false;
    if (project != null && projectOf != null) {
      final p = projectOf(m.id) ?? unfiledProject;
      // A project holds the meetings of its sub-projects too.
      final scope = project == unfiledProject || subtree == null
          ? {project}
          : subtree(project!);
      if (!scope.contains(p)) return false;
    }
    return true;
  }

  /// The meetings of [all] that pass, in the chosen order.
  List<Meeting> apply(
    Iterable<Meeting> all, {
    DateTime? now,
    required String defaultLang,
    String? Function(String meetingId)? projectOf,
    Set<String> Function(String projectId)? subtree,
    List<String> projectOrder = const [],
    List<String> manualOrder = const [],
  }) {
    final at = now ?? DateTime.now();
    final out = [
      for (final m in all)
        if (matches(
          m,
          now: at,
          defaultLang: defaultLang,
          projectOf: projectOf,
          subtree: subtree,
        ))
          m,
    ];
    switch (sort) {
      case MeetingSort.newest:
        out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case MeetingSort.oldest:
        out.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case MeetingSort.longest:
        out.sort((a, b) => b.durationSec.compareTo(a.durationSec));
      case MeetingSort.title:
        final keys = {for (final m in out) m.id: foldText(_title(m))};
        out.sort((a, b) {
          final c = keys[a.id]!.compareTo(keys[b.id]!);
          return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
        });
      case MeetingSort.project:
        // Projects in the drawer's order, meetings in no project last,
        // newest first inside each.
        final rank = {
          for (var i = 0; i < projectOrder.length; i++) projectOrder[i]: i,
        };
        int r(Meeting m) => rank[projectOf?.call(m.id)] ?? projectOrder.length;
        out.sort((a, b) {
          final c = r(a).compareTo(r(b));
          return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
        });
      case MeetingSort.manual:
        out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final ordered = manuallyOrdered(out, manualOrder);
        out
          ..clear()
          ..addAll(ordered);
    }
    return out;
  }
}

String _title(Meeting m) =>
    m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;

/// [meetings] in the dragged [order]; meetings never dragged (new ones)
/// come first, as they were.
List<Meeting> manuallyOrdered(List<Meeting> meetings, List<String> order) {
  final pos = {for (var i = 0; i < order.length; i++) order[i]: i};
  final fresh = [
    for (final m in meetings)
      if (!pos.containsKey(m.id)) m,
  ];
  final placed = [
    for (final m in meetings)
      if (pos.containsKey(m.id)) m,
  ]..sort((a, b) => pos[a.id]!.compareTo(pos[b.id]!));
  return [...fresh, ...placed];
}

/// The whole hand-made order after [shown] (part of [all], already in
/// manual order) was rearranged into [moved]: the shown meetings take the
/// places they held, in their new order; hidden ones stay where they were.
List<String> mergeManualOrder(
  List<String> all,
  List<String> shown,
  List<String> moved,
) {
  final shownSet = shown.toSet();
  final it = moved.iterator;
  return [
    for (final id in all)
      if (shownSet.contains(id)) (it..moveNext()).current else id,
  ];
}
