import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/consent_check.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

RecordSetup _setup({MeetingPrep? prep}) => RecordSetup(
  meetingType: 'general',
  meetingLang: 'vi',
  outputLang: 'vi',
  source: 'mic',
  prep: prep,
);

/// Pumps a button that runs the consent check and keeps its answer.
Future<List<bool>> _pumpGate(WidgetTester tester, RecordSetup setup) async {
  final answers = <bool>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answers.add(await confirmRecordingConsent(context, setup)),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return answers;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    await Settings.instance.load();
  });

  test('every interface language has an announcement', () {
    for (final code in languageCodes) {
      expect(announcements[code], isNotNull, reason: code);
    }
    expect(announcementFor('auto'), isNotEmpty);
  });

  test('the consent time is kept with the meeting', () {
    final at = DateTime(2026, 12, 20, 9, 30);
    final m = Meeting(
      id: 'x',
      title: 't',
      createdAt: at,
      audioFile: 'audio.m4a',
      consentAt: at,
    );
    expect(Meeting.fromJson(m.toJson()).consentAt, at);
    final old = Meeting(
      id: 'y',
      title: 't',
      createdAt: at,
      audioFile: 'audio.m4a',
    );
    expect(Meeting.fromJson(old.toJson()).consentAt, isNull);
  });

  testWidgets('asks before recording and keeps the time on yes', (
    tester,
  ) async {
    final setup = _setup();
    final answers = await _pumpGate(tester, setup);
    expect(find.text(t('consent_title')), findsOneWidget);
    expect(find.textContaining(announcements['vi']!), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('consent_ok')));
    await tester.pumpAndSettle();
    expect(answers, [true]);
    expect(setup.consentAt, isNotNull);
  });

  testWidgets('cancel stops the recording', (tester) async {
    final setup = _setup();
    final answers = await _pumpGate(tester, setup);
    await tester.tap(find.text(t('cancel')));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    expect(setup.consentAt, isNull);
  });

  testWidgets('no question when the preparation says everyone agreed', (
    tester,
  ) async {
    final setup = _setup(prep: MeetingPrep(consent: true));
    final answers = await _pumpGate(tester, setup);
    expect(find.byType(AlertDialog), findsNothing);
    expect(answers, [true]);
    expect(setup.consentAt, isNotNull);
  });

  testWidgets('"don\'t ask again" turns the reminder off', (tester) async {
    await _pumpGate(tester, _setup());
    await tester.tap(find.byKey(const ValueKey('consent_dont_ask')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('consent_ok')));
    await tester.pumpAndSettle();
    expect(Settings.instance.consentCheck, isFalse);
    final answers = await _pumpGate(tester, _setup());
    expect(find.byType(AlertDialog), findsNothing);
    expect(answers, [true]);
  });

  testWidgets('a confidential meeting is still pointed out', (tester) async {
    await Settings.instance.setBool('consentCheck', false);
    final setup = _setup(
      prep: MeetingPrep(consent: true, secrecy: 'confidential'),
    );
    final answers = await _pumpGate(tester, setup);
    expect(find.text(t('consent_conf_title')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('consent_ok')));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('the legal guide shows every point', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: LegalGuideScreen()));
    for (var i = 1; i <= legalPoints; i++) {
      final title = find.text(t('legal_${i}_t'));
      await tester.scrollUntilVisible(title, 200);
      expect(title, findsOneWidget);
      expect(t('legal_${i}_b'), isNot('legal_${i}_b'));
    }
  });
}
