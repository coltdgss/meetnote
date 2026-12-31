/// Reminders from the user's own rhythm (Android). The phone
/// works out when somebody usually records and plans a few notifications
/// ahead; nothing about it leaves the phone. Every time the app is used
/// the plan is made again from scratch, so who comes back is not reminded
/// of having been away.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../platform.dart';
import '../screens/recording_host.dart';
import '../storage.dart';
import 'prep_store.dart';

enum ReminderKind {
  /// The time of a regular meeting has passed without a recording.
  due,

  /// Not used for longer than is usual for this person.
  quiet,

  /// The last one: it says that no more will come.
  last,
}

typedef Reminder = ({ReminderKind kind, DateTime at});

/// How long after the usual start a missed meeting is mentioned.
const dueAfter = Duration(minutes: 15);

/// At least this long between two reminders of any kind.
const reminderGap = Duration(days: 7);

const _slotMinutes = 75;

/// The reminders to plan at [now], soonest first. [meetings]: when each
/// one was recorded. [sent]: the reminders shown so far. Each kind comes at
/// most once until the next recording, so three in all. [announced]: when
/// the meetings start that have a reminder of their own (meeting_alarms.dart);
/// about those nothing more is said.
List<Reminder> planReminders({
  required DateTime now,
  required Iterable<DateTime> meetings,
  Iterable<DateTime> announced = const [],
  Iterable<Reminder> sent = const [],
}) {
  final past = [
    for (final m in meetings)
      if (!m.isAfter(now)) m,
  ]..sort();
  if (past.isEmpty) return const [];
  final done = {
    for (final r in sent)
      if (r.at.isAfter(past.last)) r.kind,
  };
  var free = now;
  for (final r in sent) {
    final next = r.at.add(reminderGap);
    if (next.isAfter(free)) free = next;
  }

  final out = <Reminder>[];
  if (!done.contains(ReminderKind.due) && !_rising(past, now)) {
    final at = _nextDue(past, now, free, announced);
    if (at != null) out.add((kind: ReminderKind.due, at: at));
  }
  var from = now;
  if (!done.contains(ReminderKind.quiet)) {
    final days = (2 * usualPause(past, now)).ceil().clamp(14, 60);
    from = _usualHour(past, _later(_plusDays(now, days), free));
    out.add((kind: ReminderKind.quiet, at: from));
  }
  if (!done.contains(ReminderKind.last)) {
    out.add((
      kind: ReminderKind.last,
      at: _usualHour(past, _later(_plusDays(from, 30), free)),
    ));
  }
  return out..sort((a, b) => a.at.compareTo(b.at));
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

/// Calendar days, so a change to summer time does not move the hour.
DateTime _plusDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days, d.hour, d.minute);

/// Days on the calendar from [d] to [now]: a weekly meeting that started a
/// few minutes earlier today is still exactly 7, 14, 21 days apart.
int _age(DateTime d, DateTime now) => DateTime.utc(
  now.year,
  now.month,
  now.day,
).difference(DateTime.utc(d.year, d.month, d.day)).inDays;

int _minuteOf(DateTime d) => d.hour * 60 + d.minute;

int _middle(List<int> sorted) => sorted[sorted.length ~/ 2];

/// Whether somebody records more than before: no need to say anything.
bool _rising(List<DateTime> past, DateTime now) {
  int within(int from, int to) => past.where((m) {
    final age = _age(m, now);
    return age >= from && age < to;
  }).length;
  return within(0, 14) > within(14, 28);
}

/// Days between two days with a recording, over the last 90 days; 0 when
/// there are not two of them.
double usualPause(List<DateTime> past, DateTime now) {
  final days = {
    for (final m in past)
      if (_age(m, now) <= 90) DateTime.utc(m.year, m.month, m.day),
  }.toList()..sort();
  if (days.length < 2) return 0;
  return days.last.difference(days.first).inDays / (days.length - 1);
}

/// The next time a regular meeting would have started and was not recorded:
/// same weekday, about the same time, in at least 3 of the last 4 weeks.
DateTime? _nextDue(
  List<DateTime> past,
  DateTime now,
  DateTime free,
  Iterable<DateTime> announced,
) {
  final recent = [
    for (final m in past)
      if (_age(m, now) < 28) m,
  ];
  DateTime? best;
  for (final m in recent) {
    final same = [
      for (final o in recent)
        if (o.weekday == m.weekday &&
            (_minuteOf(o) - _minuteOf(m)).abs() <= _slotMinutes)
          o,
    ];
    final weeks = {for (final o in same) _age(o, now) ~/ 7};
    if (weeks.length < 3) continue;
    final start = _middle([for (final o in same) _minuteOf(o)]..sort());
    var day = _plusDays(now, (m.weekday - now.weekday) % 7);
    while (true) {
      final at = DateTime(day.year, day.month, day.day, 0, start);
      final known = past
          .followedBy(announced)
          .any((o) => o.difference(at).inMinutes.abs() <= _slotMinutes);
      final remind = at.add(dueAfter);
      if (!known && remind.isAfter(now) && !remind.isBefore(free)) {
        if (best == null || remind.isBefore(best)) best = remind;
        break;
      }
      day = _plusDays(day, 7);
    }
  }
  return best;
}

/// [day] at the hour this person usually records, between 9:00 and 18:00;
/// never earlier than [day] itself.
DateTime _usualHour(List<DateTime> past, DateTime day) {
  final minute = _middle([for (final m in past) _minuteOf(m)]..sort())
      .clamp(9 * 60, 18 * 60);
  final at = DateTime(day.year, day.month, day.day, 0, minute);
  return at.isBefore(day) ? _plusDays(at, 1) : at;
}

/// Keeps the phone's plan up to date and holds the switch in Settings.
class Reminders extends ChangeNotifier with WidgetsBindingObserver {
  Reminders._();
  static final Reminders instance = Reminders._();

  static const _ch = MethodChannel('meetnote/reminders');
  static const _onKey = 'habitReminders';

  SharedPreferences? _prefs;
  bool _attached = false;
  Future<void> _queue = Future.value();

  bool get on => _prefs?.getBool(_onKey) ?? true;

  Future<void> setOn(bool v) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setBool(_onKey, v);
    notifyListeners();
    await refresh();
  }

  Future<void> attach() async {
    if (!isAndroid || _attached) return;
    _attached = true;
    _prefs = await SharedPreferences.getInstance();
    WidgetsBinding.instance.addObserver(this);
    RecordingHost.instance.addListener(refresh);
    PrepStore.instance.addListener(refresh);
    await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  /// Makes the plan again, one at a time.
  Future<void> refresh() => _queue = _queue.then((_) => _refresh());

  Future<void> _refresh() async {
    try {
      final now = DateTime.now();
      await PrepStore.instance.load();
      final plan = !on
          ? const <Reminder>[]
          : planReminders(
              now: now,
              meetings: [
                for (final m in await MeetingStore.instance.list()) m.createdAt,
                // The meeting being recorded may not be in the list yet.
                if (RecordingHost.instance.active) now,
              ],
              announced: [
                for (final p in PrepStore.instance.preps)
                  if (p.startAt case final at? when p.remind >= 0) at,
              ],
              sent: [
                for (final r
                    in await _ch.invokeListMethod<Map>('sent') ?? const [])
                  if (ReminderKind.values.asNameMap()[r['kind']]
                      case final kind?)
                    (
                      kind: kind,
                      at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
                    ),
              ],
            );
      await _ch.invokeMethod<void>('plan', {
        'channel': t('rem_setting'),
        'items': [
          for (final r in plan)
            {
              'kind': r.kind.name,
              'at': r.at.millisecondsSinceEpoch,
              // No meeting names: this may show on a locked screen.
              'title': t('rem_${r.kind.name}_title'),
              'text': t('rem_${r.kind.name}'),
            },
        ],
      });
    } catch (e) {
      debugPrint('reminders: $e');
    }
  }
}
