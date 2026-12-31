/// Links a meeting to the calendar event it was recorded in, so it gets the
/// event's name and the invited people without typing.
///
/// Android reads the phone's own calendar (Google, Outlook and other
/// accounts synced to the phone) with the READ_CALENDAR permission: no
/// sign-in or Google setup. Windows reads Google Calendar through the
/// browser sign-in in google_desktop_auth.dart (calendar.readonly).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../models.dart';
import 'google_desktop_auth.dart';

class CalendarEvent {
  CalendarEvent({
    required this.title,
    required this.start,
    required this.end,
    this.attendees = const [],
    this.location = '',
    this.allDay = false,
  });

  final String title;
  final DateTime start;
  final DateTime end;
  final List<Attendee> attendees;
  final String location;
  final bool allDay;

  /// From Google Calendar's API (events.list item).
  static CalendarEvent? fromGoogle(Map<String, dynamic> j) {
    if (j['status'] == 'cancelled') return null;
    DateTime? time(Object? v) {
      if (v is! Map) return null;
      final s = (v['dateTime'] ?? v['date']) as String?;
      return s == null ? null : DateTime.tryParse(s)?.toLocal();
    }

    final start = time(j['start']), end = time(j['end']);
    if (start == null || end == null) return null;
    return CalendarEvent(
      title: '${j['summary'] ?? ''}'.trim(),
      start: start,
      end: end,
      allDay: (j['start'] as Map)['dateTime'] == null,
      location: '${j['location'] ?? ''}'.trim(),
      attendees: [
        for (final a in (j['attendees'] as List?) ?? const [])
          if (a is Map && a['resource'] != true)
            Attendee(
              name: '${a['displayName'] ?? ''}'.trim(),
              email: '${a['email'] ?? ''}'.trim(),
            ),
      ],
    );
  }

  /// Android keeps all-day events as midnight UTC: the date counts, not
  /// that moment in local time.
  static DateTime _deviceTime(Object? ms, {required bool allDay}) {
    final n = (ms as num).toInt();
    if (!allDay) return DateTime.fromMillisecondsSinceEpoch(n);
    final u = DateTime.fromMillisecondsSinceEpoch(n, isUtc: true);
    return DateTime(u.year, u.month, u.day);
  }

  /// From the Android calendar channel.
  static CalendarEvent fromDevice(Map j) => CalendarEvent(
    title: '${j['title'] ?? ''}'.trim(),
    start: _deviceTime(j['start'], allDay: j['allDay'] == true),
    end: _deviceTime(j['end'], allDay: j['allDay'] == true),
    allDay: j['allDay'] == true,
    location: '${j['location'] ?? ''}'.trim(),
    attendees: [
      for (final a in (j['attendees'] as List?) ?? const [])
        if (a is Map)
          Attendee(
            name: '${a['name'] ?? ''}'.trim(),
            email: '${a['email'] ?? ''}'.trim(),
          ),
    ],
  );
}

/// The event a recording from [start] to [end] belongs to: the timed event
/// it overlaps most, allowing for starting the recording a little early or
/// late. Null when none fits.
CalendarEvent? matchEvent(
  List<CalendarEvent> events,
  DateTime start,
  DateTime end,
) {
  const slack = Duration(minutes: 10);
  if (!end.isAfter(start)) end = start.add(const Duration(minutes: 1));
  CalendarEvent? best;
  var bestScore = 0;
  for (final e in events) {
    if (e.allDay || e.title.isEmpty) continue;
    final from = e.start.subtract(slack), to = e.end.add(slack);
    final a = start.isAfter(from) ? start : from;
    final b = end.isBefore(to) ? end : to;
    final overlap = b.difference(a).inSeconds;
    if (overlap <= 0) continue;
    // Equal overlap: the event that starts nearer the recording wins.
    final score =
        overlap * 1000 -
        e.start.difference(start).inMinutes.abs().clamp(0, 999);
    if (score > bestScore) {
      bestScore = score;
      best = e;
    }
  }
  return best;
}

/// Copies the event's name and people onto the meeting. The name replaces
/// only a title the app made up (starting with '#'), never one the user
/// typed.
void applyEvent(Meeting m, CalendarEvent e) {
  if (m.title.startsWith('#') && e.title.isNotEmpty) m.title = e.title;
  final invited = [
    for (final a in e.attendees)
      if (a.name.isNotEmpty || a.email.isNotEmpty) a,
  ];
  // People ticked before recording stay, also when nobody is invited.
  final names = {for (final a in invited) a.name.toLowerCase()};
  m.attendees = [
    ...invited,
    for (final a in m.calendarEvent == null ? m.attendees : const <Attendee>[])
      if (a.name.isNotEmpty && !names.contains(a.name.toLowerCase())) a,
  ];
  m.calendarEvent = e.title;
}

class CalendarService {
  CalendarService._();
  static final instance = CalendarService._();

  static const _channel = MethodChannel('meetnote/calendar');
  static const scope = 'https://www.googleapis.com/auth/calendar.readonly';

  bool get _android => Platform.isAndroid;

  /// Whether the app may read the calendar now, without asking.
  Future<bool> ready() async {
    try {
      if (_android) {
        return await _channel.invokeMethod<bool>('hasPermission') ?? false;
      }
      await DesktopGoogleAuth.calendar.accessToken();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Asks for access: the permission on Android, the browser sign-in on
  /// Windows. Throws DesktopAuthException when the Windows sign-in fails.
  Future<bool> connect() async {
    if (_android) {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    }
    await DesktopGoogleAuth.calendar.signIn(scope);
    return true;
  }

  Future<void> disconnect() async {
    if (!_android) await DesktopGoogleAuth.calendar.signOut();
  }

  /// Events between [from] and [to], oldest first.
  Future<List<CalendarEvent>> events(DateTime from, DateTime to) async {
    if (_android) {
      final list = await _channel.invokeListMethod<Map>('events', {
        'from': from.millisecondsSinceEpoch,
        'to': to.millisecondsSinceEpoch,
      });
      return [
        for (final e in list ?? const <Map>[]) CalendarEvent.fromDevice(e),
      ]..sort((a, b) => a.start.compareTo(b.start));
    }
    final token = await DesktopGoogleAuth.calendar.accessToken();
    final uri = Uri.https(
      'www.googleapis.com',
      '/calendar/v3/calendars/primary/events',
      {
        'timeMin': from.toUtc().toIso8601String(),
        'timeMax': to.toUtc().toIso8601String(),
        'singleEvents': 'true',
        'orderBy': 'startTime',
        'maxResults': '100',
      },
    );
    final r = await http
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      throw HttpException('calendar ${r.statusCode}: ${r.body}');
    }
    final items = (jsonDecode(r.body) as Map)['items'] as List? ?? const [];
    return [
      for (final i in items)
        if (i is Map) ?CalendarEvent.fromGoogle(Map<String, dynamic>.from(i)),
    ];
  }

  /// Links [m] to the event it was recorded in, if any. Returns true when
  /// the meeting changed.
  Future<bool> autoLink(Meeting m) async {
    final start = m.createdAt;
    final end = start.add(Duration(seconds: m.durationSec));
    final list = await events(
      start.subtract(const Duration(hours: 2)),
      end.add(const Duration(hours: 1)),
    );
    final e = matchEvent(list, start, end);
    if (e == null) return false;
    applyEvent(m, e);
    return true;
  }
}
