import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/record_setup.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What is picked in Settings must reach the feature it is about.
Future<void> _load([
  Map<String, Object> prefs = const {},
  Map<String, String> keys = const {},
]) async {
  SharedPreferences.setMockInitialValues({
    'mixLang': 'vi+ja',
    'liveLocalDefault': true,
    'liveStt': 'local',
    'meetingLang': 'auto',
    'quickLang': 'vi',
    'outputLang': 'vi',
    'meetingType': 'general',
    'glossary': '',
    'autoGlossary': false,
    'voiceMatch': false,
    'calendarLink': false,
    ...prefs,
  });
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async =>
        call.method == 'read' ? keys[(call.arguments as Map)['key']] : null,
  );
  final s = Settings.instance;
  for (final k in ApiKey.values) {
    await s.setKey(k, '');
  }
  await s.load();
}

Meeting _past(int daysAgo) => Meeting(
  id: 'p$daysAgo',
  title: '# x',
  createdAt: DateTime.now().subtract(Duration(days: daysAgo)),
  audioFile: 'audio.wav',
  status: MeetingStatus.done,
  meetingType: 'general',
  meetingLang: 'vi',
  outputLang: 'vi',
  soundSource: 'mic',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a choice just made in Settings wins over older meetings', () async {
    await _load();
    final s = Settings.instance;
    final old = [_past(1), _past(2), _past(3)];
    await s.set('outputLang', 'ja');
    await s.set('meetingType', 'negotiation');
    await s.setMeetingLang('en');
    // Kept after the app is opened again.
    await s.load();
    final r = suggestFor(old).toSetup(source: 'both');
    expect(r.outputLang, 'ja');
    expect(r.meetingType, 'negotiation');
    expect(r.meetingLang, 'en');
    // The home screen records in the same language.
    expect(s.quickLang, 'en');
    // Meetings recorded after the choice are habits again.
    final later = _past(-1);
    expect(
      suggestFor([...old, later]).toSetup(source: 'both').outputLang,
      'vi',
    );
  });

  test('the language picked on the home screen shows in Settings', () async {
    await _load();
    final s = Settings.instance;
    await s.setQuickLang('ja+en');
    expect([s.meetingLang, s.quickLang, s.mixLang], everyElement('ja+en'));
    await s.setMeetingLang('vi');
    expect([s.meetingLang, s.quickLang], everyElement('vi'));
    expect(s.mixLang, 'ja+en');
  });

  test('without a choice in Settings habits still decide', () async {
    await _load({'outputLang': 'ja'});
    expect(suggestFor([_past(1)]).toSetup(source: 'both').outputLang, 'vi');
  });

  testWidgets('text typed in a setting is kept on system back', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    final row = find.byKey(const ValueKey('page_people'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my_context')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, t('glossary_hint')),
      'PLX = new product',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Settings.instance.glossary, 'PLX = new product');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a value changed elsewhere is not overwritten', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    final row = find.byKey(const ValueKey('page_people'));
    await tester.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my_context')));
    await tester.pumpAndSettle();
    await Settings.instance.set('glossary', 'from sync');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(Settings.instance.glossary, 'from sync');
  });

  testWidgets('without a key the status says recording works', (tester) async {
    await _load();
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump();
    expect(find.text(t('status_ready')), findsOneWidget);
    expect(find.text(t('status_no_ai')), findsOneWidget);
  });

  test('no online live service once a limit is used up', () {
    final onDevice = chooseLive(
      chosen: 'soniox',
      packReady: true,
      cloud: 'soniox',
      overLimit: true,
    );
    expect(onDevice.provider, 'local');
    final none = chooseLive(
      chosen: 'soniox',
      packReady: false,
      cloud: 'soniox',
      overLimit: true,
    );
    expect(none.provider, isNull);
    expect(none.off, LiveOff.limit);
  });

  group('limits', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('limits');
      MeetingStore.instance.useRoot(dir);
    });
    tearDown(() async {
      Usage.instance.reset();
      await dir.delete(recursive: true);
    });

    Future<Meeting> process() async {
      final m = Meeting(
        id: 'm1',
        title: 'T',
        createdAt: DateTime.now(),
        audioFile: 'audio.wav',
        durationSec: 60,
        status: MeetingStatus.recorded,
        meetingLang: 'vi',
        liveStt: 'local',
        livePending: true,
        segments: [Segment(speaker: 'A', text: 'xin chào', start: 0, end: 2)],
      );
      await MeetingStore.instance.save(m);
      await File('${dir.path}/m1/audio.wav').writeAsBytes(Uint8List(32044));
      await Pipeline.instance.process('m1');
      return (await MeetingStore.instance.load('m1'))!;
    }

    test('free quota out: the on-device transcript is completed', () async {
      await _load(
        {'plan': 'free', 'freeDailyRequests': 3},
        {'key_gemini': 'k'},
      );
      final m = await process();
      expect(m.livePending, isFalse);
      expect(m.segments, hasLength(1));
      expect(m.analysis, isNull);
      expect(m.error, contains('limit_free_day'));
    });

    test('daily meeting limit still stops everything', () async {
      await _load({'plan': 'free', 'dailyMeetings': 1}, {'key_gemini': 'k'});
      await Usage.instance.countMeeting();
      final m = await process();
      expect(m.livePending, isTrue);
      expect(m.error, contains('limit_meetings_day'));
    });
  });
}
