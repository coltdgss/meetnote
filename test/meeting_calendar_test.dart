import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/due_dialog.dart';
import 'package:meetnote/screens/meeting_calendar_screen.dart';
import 'package:meetnote/screens/projects_ui.dart';
import 'package:meetnote/screens/schedule_screen.dart';
import 'package:meetnote/services/calendar.dart';
import 'package:meetnote/services/meeting_alarms.dart';
import 'package:meetnote/services/month_calendar.dart';
import 'package:meetnote/services/notify.dart';
import 'package:meetnote/services/prep_store.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

MeetingPrep _prep(
  String id,
  DateTime start, {
  int remind = 10,
  DateTime? saved,
}) => MeetingPrep(
  id: id,
  name: 'Họp $id',
  startAt: start,
  remind: remind,
  updatedAt: saved,
);

Meeting _meeting(String id, DateTime at, {String? event}) => Meeting(
  id: id,
  title: 'Ghi $id',
  createdAt: at,
  audioFile: 'a.m4a',
  durationSec: 600,
)..calendarEvent = event;

void main() {
  final start = DateTime(2026, 12, 28, 14);
  final before = DateTime(2026, 12, 26, 9);

  group('when to remind', () {
    test('the chosen time before the start, or not at all', () {
      expect(alarmTime(_prep('a', start)), DateTime(2026, 12, 28, 13, 50));
      expect(alarmTime(_prep('a', start, remind: 0)), start);
      expect(
        alarmTime(_prep('a', start, remind: 1440)),
        DateTime(2026, 12, 27, 14),
      );
      expect(alarmTime(_prep('a', start, remind: -1)), isNull);
      expect(alarmTime(MeetingPrep(id: 'a')), isNull);
    });

    test('saved too late for it: at the start', () {
      final p = _prep(
        'a',
        start,
        saved: start.subtract(const Duration(minutes: 5)),
      );
      expect(alarmTime(p), start);
    });

    test('recorded and past ones are left out, soonest first', () {
      final plan = planAlarms([
        _prep('late', start.add(const Duration(hours: 3))),
        _prep('soon', start),
        _prep('done', start)..usedAt = start,
        _prep('past', before.subtract(const Duration(days: 1))),
      ], before);
      expect(plan.map((a) => a.prep.id), ['soon', 'late']);
    });

    test('the choice is kept, and is not part of the content', () {
      final p = _prep('a', start, remind: 30);
      expect(p.copy().remind, 30);
      expect(p.contentOnly().remind, MeetingPrep.defaultRemind);
      expect(MeetingPrep.fromJson({'id': 'old'}).remind, 10);
    });

    test('a tapped reminder is told apart from a finished meeting', () {
      expect(Notify.parsePrep({'id': 'p1', 'action': 'prep'}), (
        id: 'p1',
        record: false,
      ));
      expect(Notify.parsePrep({'id': 'p1', 'action': 'prepRecord'}), (
        id: 'p1',
        record: true,
      ));
      expect(Notify.parsePrep({'id': '42', 'action': 'share'}), isNull);
    });
  });

  group('days', () {
    test('a month in whole weeks', () {
      final g = monthGrid(DateTime(2026, 12)); // starts on a Tuesday
      expect(g.first, DateTime(2026, 11, 30));
      expect(g.length, 35);
      expect(
        monthGrid(DateTime(2026, 12), firstWeekday: 0).first,
        DateTime(2026, 11, 29),
      );
    });

    test('each meeting shows once, in order of time', () {
      CalendarEvent event(String title, DateTime at, {int hours = 1}) =>
          CalendarEvent(
            title: title,
            start: at,
            end: at.add(Duration(hours: hours)),
          );
      final days = itemsByDay(
        meetings: [
          _meeting('m', DateTime(2026, 12, 28, 9, 2), event: 'Giao ban'),
        ],
        preps: [
          _prep('p', start)..calendarEvent = 'Gặp khách',
          _prep('done', DateTime(2026, 12, 28, 9))
            ..usedAt = DateTime(2026, 12, 28, 9),
          MeetingPrep(id: 'template'),
        ],
        events: [
          event('Giao ban', DateTime(2026, 12, 28, 9)),
          event('Gặp khách', start),
          event('Ăn trưa', DateTime(2026, 12, 28, 12)),
          event('Khuya', DateTime(2026, 12, 29, 23)),
          CalendarEvent(
            title: 'Nghỉ',
            start: DateTime(2026, 12, 28),
            end: DateTime(2026, 12, 30),
            allDay: true,
          ),
        ],
      );
      expect(
        [
          for (final i in days[DateTime(2026, 12, 28)]!)
            i.meeting?.id ?? i.prep?.id ?? i.event!.title,
        ],
        ['Nghỉ', 'm', 'Ăn trưa', 'p'],
      );
      expect(days[DateTime(2026, 12, 29)]!.length, 2);
      expect(days.containsKey(DateTime(2026, 12, 30)), isFalse);
    });

    test('an all-day event of the phone stays on its date', () {
      final e = CalendarEvent.fromDevice({
        'title': 'Tết',
        'start': DateTime.utc(2027, 2, 6).millisecondsSinceEpoch,
        'end': DateTime.utc(2027, 2, 7).millisecondsSinceEpoch,
        'allDay': true,
      });
      expect(e.start, DateTime(2027, 2, 6));
      expect(e.end, DateTime(2027, 2, 7));
    });
  });

  group('screens', () {
    late Directory docs;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      docs = Directory.systemTemp.createTempSync('cal');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => docs.path,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
      PrepStore.instance
        ..dirOverride = (() async => docs)
        ..preps = [];
      MeetingAlarms.instance.toRecord.value = null;
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester tester, Widget home, Size size) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: home));
      await settle(tester);
    }

    testWidgets('the calendar shows a day, and Start on what is due', (
      tester,
    ) async {
      final now = DateTime.now();
      final p = _prep('nay', now.add(const Duration(minutes: 1)));
      await tester.runAsync(() async {
        await PrepStore.instance.reload();
        await PrepStore.instance.save(p);
        await MeetingStore.instance.save(_meeting('m1', now));
      });
      await open(tester, const MeetingCalendarScreen(), const Size(400, 900));
      expect(find.text('Ghi m1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cal_next')));
      await settle(tester);
      expect(find.text('Ghi m1'), findsNothing);
      expect(find.text(t('cal_empty')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cal_today')));
      await settle(tester);

      // Just before midnight it belongs to tomorrow.
      if (dayOf(p.startAt!) == dayOf(now)) {
        expect(find.text('Họp nay'), findsOneWidget);
        await tester.tap(find.byTooltip(t('upcoming_start')));
        expect(MeetingAlarms.instance.toRecord.value?.id, 'nay');
      }
    });

    testWidgets('a wide window shows the month beside the day', (tester) async {
      await open(tester, const MeetingCalendarScreen(), const Size(1100, 700));
      expect(tester.takeException(), isNull);
      expect(find.byType(VerticalDivider), findsOneWidget);
    });

    testWidgets('a meeting is set for the chosen day with a reminder', (
      tester,
    ) async {
      final day = dayOf(DateTime.now()).add(const Duration(days: 40));
      await tester.runAsync(PrepStore.instance.reload);
      await open(tester, ScheduleScreen(day: day), const Size(400, 1400));
      expect(find.text(t('cal_add')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sched_remind')));
      await settle(tester);
      await tester.tap(find.text(remindLabel(30)));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('sched_save')));
      await settle(tester);
      final saved = PrepStore.instance.preps.single;
      expect(saved.remind, 30);
      expect(saved.startAt, DateTime(day.year, day.month, day.day, 9));
    });

    testWidgets('a reminder opens the meeting with a Start button', (
      tester,
    ) async {
      final p = _prep('x', DateTime.now().add(const Duration(minutes: 10)));
      await open(
        tester,
        Builder(
          builder: (c) => TextButton(
            onPressed: () => showDueMeeting(c, p),
            child: const Text('go'),
          ),
        ),
        const Size(400, 800),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Họp x'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('due_record')));
      await tester.pumpAndSettle();
      expect(MeetingAlarms.instance.toRecord.value, p);
    });

    testWidgets('on a computer it comes up once while the app is open', (
      tester,
    ) async {
      final now = DateTime.now();
      final told = <String>[];
      await tester.runAsync(() async {
        await PrepStore.instance.reload();
        await PrepStore.instance.save(
          _prep('pc', now.add(const Duration(minutes: 20))),
        );
      });
      final a = MeetingAlarms.instance..onDue = (p) => told.add(p.id);
      addTearDown(() => a.onDue = null);
      a.tick(now.add(const Duration(minutes: 5)));
      expect(told, isEmpty);
      a.tick(now.add(const Duration(minutes: 11)));
      a.tick(now.add(const Duration(minutes: 12)));
      expect(told, ['pc']);
    });

    testWidgets('the menu has both, also on a phone on its side', (
      tester,
    ) async {
      for (final size in const [Size(400, 860), Size(800, 360)]) {
        await open(
          tester,
          const Scaffold(body: ProjectDrawer(meetings: [], docked: true)),
          size,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('menu_schedule')),
          60,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('menu_calendar')), findsOneWidget);
      }
    });
  });
}
