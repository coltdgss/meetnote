/// What the meeting calendar shows on each day (lịch họp): recorded
/// meetings, meetings set for a time, and the events of the phone's or
/// Google's calendar.
library;

import '../models.dart';
import 'calendar.dart';

class CalendarItem {
  CalendarItem.recorded(Meeting m)
    : at = m.createdAt.toLocal(),
      meeting = m,
      prep = null,
      event = null;
  CalendarItem.planned(MeetingPrep p)
    : at = p.startAt!,
      meeting = null,
      prep = p,
      event = null;
  CalendarItem.event(CalendarEvent e)
    : at = e.start,
      meeting = null,
      prep = null,
      event = e;

  final DateTime at;
  final Meeting? meeting;
  final MeetingPrep? prep;
  final CalendarEvent? event;
}

/// The day [d] falls on, to compare days with.
DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Everything by day, each day in order of time, all-day events first. A
/// calendar event that a prepared or recorded meeting came from shows only
/// as that meeting, and so does a prepared meeting that was recorded.
Map<DateTime, List<CalendarItem>> itemsByDay({
  Iterable<Meeting> meetings = const [],
  Iterable<MeetingPrep> preps = const [],
  Iterable<CalendarEvent> events = const [],
}) {
  final out = <DateTime, List<CalendarItem>>{};
  void add(DateTime day, CalendarItem i) => (out[dayOf(day)] ??= []).add(i);
  final known = <(String, DateTime)>{};
  for (final m in meetings) {
    final i = CalendarItem.recorded(m);
    add(i.at, i);
    if (m.calendarEvent case final e?) known.add((e, dayOf(i.at)));
  }
  for (final p in preps) {
    if (!p.scheduled) continue;
    if (p.calendarEvent.isNotEmpty) {
      known.add((p.calendarEvent, dayOf(p.startAt!)));
    }
    if (!p.used) add(p.startAt!, CalendarItem.planned(p));
  }
  for (final e in events) {
    if (e.title.isEmpty) continue;
    if (!e.allDay && known.contains((e.title, dayOf(e.start)))) continue;
    // One that ends at midnight is not on the next day.
    var day = dayOf(e.start);
    do {
      add(day, CalendarItem.event(e));
      day = DateTime(day.year, day.month, day.day + 1);
    } while (day.isBefore(e.end));
  }
  int first(CalendarItem i) => i.event?.allDay == true ? 0 : 1;
  for (final list in out.values) {
    list.sort((a, b) {
      final c = first(a) - first(b);
      return c != 0 ? c : a.at.compareTo(b.at);
    });
  }
  return out;
}

/// The days of the weeks that [month] touches, from the week's first day
/// ([firstWeekday]: 0 is Sunday).
List<DateTime> monthGrid(DateTime month, {int firstWeekday = 1}) {
  final first = DateTime(month.year, month.month);
  final lead = (first.weekday % 7 - firstWeekday + 7) % 7;
  final days = DateTime(month.year, month.month + 1, 0).day;
  final cells = ((lead + days) / 7).ceil() * 7;
  return [
    for (var i = 0; i < cells; i++)
      DateTime(month.year, month.month, 1 - lead + i),
  ];
}
