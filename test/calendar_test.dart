import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/calendar.dart';
import 'package:meetnote/services/prompts.dart';

CalendarEvent ev(String title, int h1, int m1, int h2, int m2) => CalendarEvent(
  title: title,
  start: DateTime(2026, 12, 9, h1, m1),
  end: DateTime(2026, 12, 9, h2, m2),
);

void main() {
  final day = DateTime(2026, 12, 9);
  DateTime at(int h, int m) => day.add(Duration(hours: h, minutes: m));

  test('the event overlapping the recording most is picked', () {
    final events = [
      ev('Giao ban', 9, 0, 9, 30),
      ev('Họp khách hàng', 9, 30, 11, 0),
      CalendarEvent(
        title: 'Nghỉ phép',
        start: day,
        end: day.add(const Duration(days: 1)),
        allDay: true,
      ),
    ];
    expect(matchEvent(events, at(9, 25), at(10, 40))?.title, 'Họp khách hàng');
    expect(matchEvent(events, at(8, 55), at(9, 28))?.title, 'Giao ban');
    expect(matchEvent(events, at(14, 0), at(15, 0)), isNull);
  });

  test('a recording started a few minutes early still matches', () {
    expect(
      matchEvent(
        [ev('1-1 với Lan', 15, 0, 15, 30)],
        at(14, 52),
        at(14, 53),
      )?.title,
      '1-1 với Lan',
    );
  });

  test('Google events are read with their people, rooms left out', () {
    final e = CalendarEvent.fromGoogle({
      'summary': 'Sprint review',
      'start': {'dateTime': '2026-12-09T10:00:00+07:00'},
      'end': {'dateTime': '2026-12-09T11:00:00+07:00'},
      'attendees': [
        {'email': 'lan@x.vn', 'displayName': 'Lan'},
        {'email': 'room@x.vn', 'resource': true},
        {'email': 'tanaka@y.jp'},
      ],
    })!;
    expect(e.title, 'Sprint review');
    expect(e.allDay, isFalse);
    expect(e.attendees.map((a) => a.label), ['Lan', 'tanaka']);
    expect(CalendarEvent.fromGoogle({'status': 'cancelled'}), isNull);
  });

  test('the event names only a meeting the user has not named', () {
    final m = Meeting(
      id: 'a',
      title: '# Cuộc họp 09/12',
      createdAt: day,
      audioFile: 'a.wav',
    );
    final e = CalendarEvent(
      title: 'Sprint review',
      start: day,
      end: day,
      attendees: const [Attendee(name: 'Lan', email: 'lan@x.vn')],
    );
    applyEvent(m, e);
    expect(m.title, 'Sprint review');
    expect(m.calendarEvent, 'Sprint review');
    m.title = 'Tên tôi đặt';
    applyEvent(m, e);
    expect(m.title, 'Tên tôi đặt');

    final back = Meeting.fromJson(m.toJson());
    expect(back.attendees.single.email, 'lan@x.vn');
    expect(back.calendarEvent, 'Sprint review');
    expect(transcriptForPrompt(m), contains('Invited (from the calendar'));
  });
}
