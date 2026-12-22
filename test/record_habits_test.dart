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

  group('setup remembered per kind of meeting', () {
    const kept = {
      'negotiation': TypeSetup(
        meetingLang: 'ja',
        outputLang: 'vi',
        source: 'both',
        micMode: 'near',
        projectId: 'p1',
      ),
    };
    final history = [
      for (var d = 1; d <= 5; d++)
        PastRecording(
          at: DateTime(2026, 12, 14 - d, 15),
          meetingType: 'general',
          meetingLang: 'vi',
          outputLang: 'en',
          source: 'mic',
        ),
      PastRecording(
        at: DateTime(2026, 11, 3, 15),
        meetingType: 'interview',
        meetingLang: 'en',
        source: 'system',
        projectId: 'p2',
      ),
    ];

    test('choosing the kind fills in everything else', () {
      final s = suggestRecordSetup(
        now: _now,
        history: history,
        defaults: _defaults,
        pickedType: 'negotiation',
        typeSetups: kept,
      ).toSetup();
      expect(s.meetingType, 'negotiation');
      expect(s.meetingLang, 'ja');
      expect(s.outputLang, 'vi');
      expect(s.source, 'both');
      expect(s.micMode, 'near');
      expect(s.projectId, 'p1');
    });

    test('a kind never set up here follows its latest meeting', () {
      final s = suggestRecordSetup(
        now: _now,
        history: history,
        defaults: _defaults,
        pickedType: 'interview',
      );
      expect(s.meetingLang.value, 'en');
      expect(s.meetingLang.reason, HabitReason.type);
      expect(s.source.value, 'system');
      expect(s.project.value, 'p2');
      // That meeting did not say: the usual habit stays.
      expect(s.outputLang.value, 'en');
      expect(s.outputLang.reason, HabitReason.usual);
      expect(s.micMode, isNull);
    });

    test('what this device or the projects no longer have is skipped', () {
      final s = suggestRecordSetup(
        now: _now,
        history: history,
        defaults: _defaults,
        pickedType: 'negotiation',
        typeSetups: kept,
        sources: {'mic'},
        projects: {'p2'},
      );
      expect(s.source.value, 'mic');
      expect(s.project.value, isNull);
    });

    test('the project open on the home screen still wins', () {
      final s = suggestRecordSetup(
        now: _now,
        history: history,
        defaults: const RecordDefaults(
          meetingType: 'general',
          meetingLang: 'auto',
          outputLang: 'vi',
          source: 'mic',
          projectId: 'home',
        ),
        pickedType: 'negotiation',
        typeSetups: kept,
      );
      expect(s.project.value, 'home');
    });

    test('a guessed kind gives way to the weekly slot', () {
      final s = suggestRecordSetup(
        now: _now,
        history: [
          for (var w = 1; w <= 3; w++)
            PastRecording(
              at: DateTime(2026, 12, 14 - 7 * w, 9),
              meetingType: 'negotiation',
              meetingLang: 'ko',
            ),
        ],
        defaults: _defaults,
        typeSetups: kept,
      );
      expect(s.meetingType.value, 'negotiation');
      expect(s.meetingLang.value, 'ko');
      expect(s.source.value, 'both');
    });
  });

  testWidgets('Start remembers the setup; choosing the kind brings it back', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final packs = Directory.systemTemp.createTempSync('packs');
    addTearDown(() => packs.deleteSync(recursive: true));
    LocalPacks.rootDir = () async => packs;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    final s = Settings.instance;
    await s.load();
    tester.view.physicalSize = const Size(1000, 2800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    RecordSetup? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<RecordSetup>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RecordSetupSheet(
                    meetings: const [],
                    systemOk: true,
                    startLang: 'vi',
                    findEvent: () async => null,
                  ),
                );
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    Future<void> choose(String row, String value) async {
      await tester.tap(find.text(t(row)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(value).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    Future<void> start() async {
      await tester.tap(find.text(t('record_setup_start')));
      await tester.pumpAndSettle();
    }

    await open();
    await choose('meeting_type', t('type_negotiation'));
    await choose('sound_source', t('source_both'));
    await choose('mic_mode', t('mic_near'));
    await start();
    expect(result!.micMode, 'near');

    // Kept over a restart of the app.
    s.typeSetups = {};
    await s.load();
    expect(s.typeSetups['negotiation']?.source, 'both');

    // Another kind does not inherit it.
    await open();
    await start();
    expect(result!.meetingType, 'general');
    expect(result!.source, 'mic');
    expect(result!.micMode, isNull);

    await s.rememberTypeSetup(
      'negotiation',
      const TypeSetup(
        meetingLang: 'ja',
        outputLang: 'en',
        source: 'both',
        micMode: 'near',
      ),
    );
    await open();
    // Changed by hand first: choosing the kind leaves it alone.
    await choose('output_lang', outputLangOptions()['ko']!);
    await choose('meeting_type', t('type_negotiation'));
    expect(find.text(t('why_type')), findsWidgets);
    await start();
    expect(result!.meetingLang, 'ja');
    expect(result!.source, 'both');
    expect(result!.micMode, 'near');
    expect(result!.outputLang, 'ko');
    expect(s.quickLang, 'ja');
  });
}
