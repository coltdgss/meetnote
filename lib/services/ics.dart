import 'dart:convert';

import '../brand.dart';
import '../models.dart';

/// Action items that have a clear due date, as all-day events in one
/// calendar file (.ics) that Google Calendar, Outlook or the phone's
/// calendar can import. Nothing is sent anywhere; the user shares the file.
/// Returns null when no item has a date the app can read.
String? actionItemsIcs(Meeting m, {DateTime? now}) {
  final items = (m.analysis?['action_items'] as List?) ?? const [];
  final stamp = _utc(now ?? DateTime.now());
  final events = StringBuffer();
  var n = 0;
  for (final e in items) {
    if (e is! Map) continue;
    final task = '${e['task'] ?? ''}'.trim();
    final due = parseDue('${e['due'] ?? ''}', after: m.createdAt);
    if (task.isEmpty || due == null) continue;
    final owner = '${e['owner'] ?? ''}'.trim();
    final title = m.title.startsWith('#')
        ? m.title.substring(1).trim()
        : m.title;
    n++;
    events
      ..write('BEGIN:VEVENT\r\n')
      ..write('UID:meetnote-${m.id}-$n@meetnote.app\r\n')
      ..write('DTSTAMP:$stamp\r\n')
      ..write('DTSTART;VALUE=DATE:${_day(due)}\r\n')
      ..write('DTEND;VALUE=DATE:${_day(due.add(const Duration(days: 1)))}\r\n')
      ..write(
        _fold('SUMMARY:${_text(owner.isEmpty ? task : '$task ($owner)')}'),
      )
      ..write(_fold('DESCRIPTION:${_text('${Brand.name}: $title')}'))
      ..write('END:VEVENT\r\n');
  }
  if (n == 0) return null;
  return 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//MeetNote//VI\r\n'
      'CALSCALE:GREGORIAN\r\n$events'
      'END:VCALENDAR\r\n';
}

/// A due date written as 2026-12-15, 2026/12/15, 15/12/2026, 15-12-2026,
/// 15/12 or 12月15日 (no year: the next such day after [after]).
DateTime? parseDue(String s, {required DateTime after}) {
  DateTime? ok(int y, int mo, int d) {
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final v = DateTime(y, mo, d);
    return v.month == mo ? v : null;
  }

  var m = RegExp(r'(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})').firstMatch(s);
  if (m != null) {
    return ok(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(r'(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})').firstMatch(s);
  if (m != null) {
    return ok(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
  int? d, mo;
  m = RegExp(r'(\d{1,2})月(\d{1,2})日').firstMatch(s);
  if (m != null) {
    mo = int.parse(m[1]!);
    d = int.parse(m[2]!);
  } else {
    m = RegExp(r'(?<!\d)(\d{1,2})/(\d{1,2})(?![\d/])').firstMatch(s);
    if (m != null) {
      d = int.parse(m[1]!);
      mo = int.parse(m[2]!);
    }
  }
  if (d == null || mo == null) return null;
  final start = DateTime(after.year, after.month, after.day);
  final thisYear = ok(after.year, mo, d);
  if (thisYear != null && !thisYear.isBefore(start)) return thisYear;
  return ok(after.year + 1, mo, d);
}

String _two(int v) => v.toString().padLeft(2, '0');
String _day(DateTime d) => '${d.year}${_two(d.month)}${_two(d.day)}';
String _utc(DateTime t) {
  final u = t.toUtc();
  return '${_day(u)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
}

String _text(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll('\n', r'\n');

/// Lines longer than 75 bytes continue on the next line after a space.
String _fold(String line) {
  final out = StringBuffer();
  var bytes = 0;
  for (final r in line.runes) {
    final ch = String.fromCharCode(r);
    final n = r < 0x80 ? 1 : (r < 0x800 ? 2 : (r < 0x10000 ? 3 : 4));
    if (bytes + n > 74) {
      out.write('\r\n ');
      bytes = 1;
    }
    out.write(ch);
    bytes += n;
  }
  out.write('\r\n');
  return out.toString();
}

/// The calendar file as UTF-8 bytes.
List<int> utf8Bytes(String s) => utf8.encode(s);
