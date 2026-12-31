import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/reminders.dart';

/// Wednesday 23 December 2026, 12:00.
final now = DateTime(2026, 12, 23, 12);
DateTime ago(int days, [int hour = 10, int minute = 0]) =>
    DateTime(now.year, now.month, now.day - days, hour, minute);

Reminder? of(ReminderKind k, List<Reminder> plan) =>
    plan.where((r) => r.kind == k).firstOrNull;

void main() {
  /// Every Friday at about 10:00, five weeks in a row, last on 18 December.
  final fridays = [ago(5), ago(12, 10, 10), ago(19, 9, 50), ago(26), ago(33)];

  test('reminds after a regular meeting time passed without a recording', () {
    final plan = planReminders(now: now, meetings: fridays);
    expect(of(ReminderKind.due, plan)!.at, DateTime(2026, 12, 25, 10, 15));
    // Recorded on that day: the next one is a week later.
    final then = DateTime(2026, 12, 25, 10, 5);
    final next = planReminders(now: then, meetings: [...fridays, then]);
    expect(of(ReminderKind.due, next)!.at, DateTime(2027, 1, 1, 10, 20));
  });

  test('a meeting set for that time has its own reminder: one is enough', () {
    final plan = planReminders(
      now: now,
      meetings: fridays,
      announced: [DateTime(2026, 12, 25, 10, 30)],
    );
    expect(of(ReminderKind.due, plan)!.at, DateTime(2027, 1, 1, 10, 15));
  });

  test('says nothing without a rhythm, or when use is going up', () {
    final odd = [ago(1, 9), ago(9, 15), ago(17, 11), ago(25, 16)];
    expect(
      of(ReminderKind.due, planReminders(now: now, meetings: odd)),
      isNull,
    );
    final more = [...fridays, ago(1, 14), ago(2, 16)];
    expect(
      of(ReminderKind.due, planReminders(now: now, meetings: more)),
      isNull,
    );
    expect(planReminders(now: now, meetings: const []), isEmpty);
  });

  test('waits twice the usual pause, at least 14 days, at the usual hour', () {
    final weekly = of(
      ReminderKind.quiet,
      planReminders(now: now, meetings: fridays),
    )!;
    expect(weekly.at, DateTime(2027, 1, 7, 10));
    final monthly = of(
      ReminderKind.quiet,
      planReminders(now: now, meetings: [ago(2), ago(32), ago(62)]),
    )!;
    expect(monthly.at.difference(now).inDays, inInclusiveRange(59, 61));
    final night = of(
      ReminderKind.quiet,
      planReminders(now: now, meetings: [ago(2, 23), ago(3, 22)]),
    )!;
    expect(night.at.hour, 18);
  });

  test('coming back moves everything on', () {
    final before = planReminders(now: now, meetings: fridays);
    final later = DateTime(2027, 1, 4, 12);
    final after = planReminders(now: later, meetings: [...fridays, later]);
    expect(
      of(
        ReminderKind.quiet,
        after,
      )!.at.isAfter(of(ReminderKind.quiet, before)!.at),
      isTrue,
    );
  });

  test('each kind once until the next recording, a week apart', () {
    var sent = <Reminder>[];
    // The user opens the app every third day but never records again.
    for (var d = 0; d < 400; d += 3) {
      final day = DateTime(2026, 12, 23 + d, 12);
      final plan = planReminders(now: day, meetings: fridays, sent: sent);
      sent = [...sent, ...plan.where((r) => r.at.difference(day).inHours < 72)];
    }
    // Never opens it again: all of the first plan is shown.
    final all = planReminders(now: now, meetings: fridays);
    for (final list in [sent, all]) {
      expect(list.length, lessThanOrEqualTo(3));
      expect(list.map((r) => r.kind).toSet(), hasLength(list.length));
      for (var i = 1; i < list.length; i++) {
        expect(list[i].at.difference(list[i - 1].at) >= reminderGap, isTrue);
      }
    }
    expect(all.map((r) => r.kind), ReminderKind.values);
    expect(
      planReminders(
        now: all.last.at.add(const Duration(days: 9)),
        meetings: fridays,
        sent: all,
      ),
      isEmpty,
    );
    // A new recording starts afresh.
    final back = all.last.at.add(const Duration(days: 9));
    expect(
      planReminders(now: back, meetings: [...fridays, back], sent: all),
      isNotEmpty,
    );
  });
}
