import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _defaults = RecordDefaults(
  meetingType: 'general',
  meetingLang: 'auto',
  outputLang: 'vi',
  source: 'mic',
);

// Monday 14 Dec 2026, 09:05.
final _now = DateTime(2026, 12, 14, 9, 5);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no history: everything comes from Settings', () {
    final s = suggestRecordSetup(
      now: _now,
      history: const [],
      defaults: _defaults,
    );
    expect(s.meetingType.value, 'general');
    expect(s.meetingType.reason, HabitReason.setting);
    expect(s.source.value, 'mic');
    expect(s.project.value, isNull);
    expect(s.title, isNull);
  });

  test('the most used choice wins, newer meetings counting more', () {
    final s = suggestRecordSetup(
      now: _now,
      history: [
        // Three old Japanese meetings, two recent Vietnamese ones.
        for (var i = 0; i < 3; i++)
          PastRecording(
            at: _now.subtract(Duration(days: 150 + i)),
            meetingLang: 'ja',
          ),
        for (var i = 0; i < 2; i++)
          PastRecording(
            at: _now.subtract(Duration(days: 2 + i, hours: 5)),
            meetingLang: 'vi',
          ),
      ],
      defaults: _defaults,
    );
    expect(s.meetingLang.value, 'vi');
    expect(s.meetingLang.reason, HabitReason.usual);
  });

  test('the weekly meeting at this time wins over everyday habits', () {
    final s = suggestRecordSetup(
      now: _now,
      history: [
        // Last Mondays at 9:00: stand-ups named "Họp đầu tuần".
        for (var w = 1; w <= 3; w++)
          PastRecording(
            at: DateTime(2026, 12, 14 - 7 * w, 9),
            title: 'Họp đầu tuần',
            meetingType: 'standup',
            source: 'both',
          ),
        // Many afternoon meetings this week with the general template.
        for (var d = 1; d <= 5; d++)
          PastRecording(
            at: DateTime(2026, 12, 14 - d, 15),
            title: '# Cuộc họp',
            meetingType: 'general',
            source: 'mic',
          ),
      ],
      defaults: _defaults,
    );
    expect(s.meetingType.value, 'standup');
    expect(s.meetingType.reason, HabitReason.timeSlot);
    expect(s.source.value, 'both');
    expect(s.title?.value, 'Họp đầu tuần');
  });

  test('a calendar event brings what was used for the same event', () {
    final s = suggestRecordSetup(
      now: _now,
      calendarEvent: 'Sync with Tokyo team',
      history: [
        PastRecording(
          at: _now.subtract(const Duration(days: 20, hours: 3)),
          calendarEvent: 'Sync with Tokyo team',
          meetingLang: 'ja',
          outputLang: 'both',
          projectId: 'p1',
        ),
        for (var d = 1; d <= 6; d++)
          PastRecording(
            at: _now.subtract(Duration(days: d, hours: 2)),
            meetingLang: 'vi',
            outputLang: 'vi',
          ),
      ],
      defaults: _defaults,
      projects: const {'p1'},
    );
    expect(s.meetingLang.value, 'ja');
    expect(s.meetingLang.reason, HabitReason.calendar);
    expect(s.outputLang.value, 'both');
    expect(s.project.value, 'p1');
    expect(s.title?.value, 'Sync with Tokyo team');
  });

  test('values no longer offered and deleted projects are skipped', () {
    final s = suggestRecordSetup(
      now: _now,
      history: [
        PastRecording(
          at: _now.subtract(const Duration(days: 1)),
          source: 'both',
          projectId: 'gone',
          meetingType: 'old_template',
        ),
      ],
      defaults: _defaults,
      sources: const {'mic'},
      projects: const {'p1'},
      meetingTypes: const {'general', 'standup'},
    );
    expect(s.source.value, 'mic');
    expect(s.project.value, isNull);
    expect(s.meetingType.value, 'general');
  });

  test('the project open on the home screen wins over habits', () {
    final s = suggestRecordSetup(
      now: _now,
      history: [
        PastRecording(
          at: _now.subtract(const Duration(days: 1)),
          projectId: 'p1',
        ),
      ],
      defaults: const RecordDefaults(
        meetingType: 'general',
        meetingLang: 'auto',
        outputLang: 'vi',
        source: 'mic',
        projectId: 'p2',
      ),
    );
    expect(s.project.value, 'p2');
  });

  test('choices made before recording are saved with the meeting', () {
    final m = Meeting(
      id: 'a',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.wav',
      meetingLang: 'ja',
      soundSource: 'both',
    );
    final back = Meeting.fromJson(m.toJson());
    expect(back.meetingLang, 'ja');
    expect(back.soundSource, 'both');
    final p = PastRecording.of(back, projectId: 'x');
    expect(p.meetingLang, 'ja');
    expect(p.source, 'both');
    expect(p.projectId, 'x');
  });

  testWidgets('setup sheet starts with the suggestions in one tap', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'uiLang': 'vi'});
    // On device is the default live choice: the sheet looks for packs.
    final packs = Directory.systemTemp.createTempSync('packs');
    LocalPacks.rootDir = () async => packs;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Encrypted key storage is not available in unit tests.
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    await Settings.instance.load();
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final meetings = [
      for (var w = 1; w <= 2; w++)
        Meeting(
          id: 'm$w',
          title: 'Họp tuần',
          createdAt: now.subtract(Duration(days: 7 * w)),
          audioFile: 'a.wav',
          status: MeetingStatus.done,
          meetingType: 'standup',
          meetingLang: 'ja',
        ),
    ];
    RecordSetup? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showModalBottomSheet<RecordSetup>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => RecordSetupSheet(
                      meetings: meetings,
                      systemOk: true,
                      findEvent: () async => null,
                    ),
                  );
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(t('record_setup_title')), findsOneWidget);
    // The details stay behind one button.
    expect(find.text(t('type_standup')), findsNothing);
    await tester.tap(find.text(t('preset_advanced')));
    await tester.pumpAndSettle();
    expect(find.text(t('type_standup')), findsOneWidget);
    expect(find.text(t('why_time_slot')), findsWidgets);
    // Start is in sight without scrolling.
    await tester.tap(find.text(t('record_setup_start')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.meetingType, 'standup');
    expect(result!.meetingLang, 'ja');
    expect(result!.title, 'Họp tuần');
    expect(Settings.instance.askBeforeRecord, isTrue);
  });
}
