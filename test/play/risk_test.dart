/// What the commercial edition leaves out or words differently for legal,
/// store or licence reasons (Owner, 24/12/2026). Run with:
/// flutter test --dart-define=MEETNOTE_PLAY=true test/play
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/edition.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/legal.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/screens/consent_check.dart';
import 'package:meetnote/screens/people_screen.dart';
import 'package:meetnote/screens/settings_screen.dart';
import 'package:meetnote/screens/speakers_screen.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/model_credits.dart';
import 'package:meetnote/services/people.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/record_habits.dart';
import 'package:meetnote/services/speaker_turns.dart';
import 'package:meetnote/services/voice_engine.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!isPlayEdition) {
    test('the commercial edition', () {}, skip: 'needs MEETNOTE_PLAY=true');
    return;
  }

  // One folder for all: the people list keeps the first it was given.
  final dir = Directory.systemTemp.createTempSync('risk');
  setUp(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in const [
      'plugins.flutter.io/path_provider',
      'plugins.it_nomads.com/flutter_secure_storage',
      'flutter_foreground_task/methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (c) async => name.endsWith('path_provider')
            ? dir.path
            : c.method.startsWith('is')
            ? true
            : null,
      );
    }
    SharedPreferences.setMockInitialValues({
      'uiLang': 'en',
      // Set by an earlier build, or restored from a backup.
      'voiceMatch': true,
      'consentCheck': false,
    });
    await Settings.instance.load();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Future<void> show(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: w));
    await tester.pumpAndSettle();
  }

  test('no voice print is made, even with the model on the device', () async {
    expect(Settings.instance.voiceMatch, isFalse);
    final f = File('${dir.path}/voice/$voiceModelId.onnx')
      ..createSync(recursive: true);
    final raf = f.openSync(mode: FileMode.write)..truncateSync(voiceModelBytes);
    raf.closeSync();
    expect(await VoiceEngine.instance.ready(), isFalse);
    final lines = [Segment(speaker: 'A', text: 'Hi', start: 0, end: 5)];
    if (!speakersApartAllowed) {
      expect(await speakerTurns('none.wav', 5), isNull);
      final unknown = [lines.single.withSpeaker(unknownSpeaker)];
      final out = await tellSpeakersApart(unknown, 'none.wav', 5);
      expect(out.single.speaker, 'A');
    }
    final m = Meeting(
      id: 'm',
      title: 'T',
      createdAt: DateTime(2027),
      audioFile: 'a.wav',
      status: MeetingStatus.done,
      segments: lines,
    );
    await recognizeVoices(m, 'none.wav');
    expect(m.speakerPrints, isEmpty);
  });

  test('every speech model offered is credited, with its licence', () async {
    expect(localPackFor('vi')!.kind, LocalModelKind.transducer);
    expect(expertPacksFor('vi+ko').values.map((p) => p.kind), [
      LocalModelKind.transducer,
      LocalModelKind.senseVoice,
    ]);
    addModelCredits();
    final credits = {
      await for (final e in LicenseRegistry.licenses)
        for (final p in e.packages)
          if (p.startsWith('Speech model: '))
            p: e.paragraphs.map((x) => x.text).join(' '),
    };
    for (final pack in localPacks) {
      final (name, licence) = switch (pack.kind) {
        LocalModelKind.transducer => (
          'Zipformer for Vietnamese',
          'Apache License 2.0',
        ),
        LocalModelKind.senseVoice => (
          'SenseVoiceSmall',
          'FunASR Model Open Source License Agreement 1.1',
        ),
        LocalModelKind.nemoTransducer => ('0.6B v3', 'CC BY 4.0'),
        LocalModelKind.nemoCtc => ('0.6B for Japanese', 'CC BY 4.0'),
        LocalModelKind.dolphin => ('Dolphin', 'Apache License 2.0'),
        LocalModelKind.omnilingual => ('Omnilingual', 'Apache License 2.0'),
        LocalModelKind.whisper => ('Whisper', 'MIT License'),
        LocalModelKind.cohereNano => (
          'Cohere Transcribe 2.0 Nano',
          'Apache License 2.0',
        ),
      };
      final entry = credits.entries.firstWhere((e) => e.key.contains(name));
      expect(entry.value, contains(licence), reason: pack.id);
    }
  });

  test('no text promises the dictionary or telling voices apart', () {
    for (final l in languageCodes) {
      Settings.instance.uiLang = l;
      for (final k in ['about_text', 'lang_packs_desc', 'term_meanings_desc']) {
        expect(t(k), t('${k}_play'), reason: '$l $k');
      }
    }
  });

  test('reports never rate a person', () {
    final one = meetingTypeRule('one_on_one');
    expect(one, contains('do not infer or comment on their health'));
    final interview = meetingTypeRule('interview');
    expect(interview, contains('Do not rate or rank the candidate'));
    expect(interview, isNot(contains('strengths/concerns')));
    expect(meetingTypeRule('sales'), contains('sales/client'));
  });

  test('the legal texts name what live translation sends to Google', () {
    final privacy = File(LegalDoc.privacy.asset('en')).readAsStringSync();
    expect(privacy, contains('ML Kit'));
    expect(privacy, contains('source and target languages'));
    expect(privacy, contains('not sent to Google'));
    final support = File('assets/legal/play/support_en.md').readAsStringSync();
    expect(support, contains('https://cloud.google.com/translate'));
    final store = File('docs/PLAY_STORE_COMMERCIAL.md').readAsStringSync();
    expect(store, contains('SCHEDULE_EXACT_ALARM'));
    expect(store, contains('powered by Google Translate'));
  });

  test('the legal texts promise no voice recognition', () {
    final privacy = File(LegalDoc.privacy.asset('en')).readAsStringSync();
    expect(privacy, contains('does not make voice prints'));
    expect(privacy, isNot(contains('voice sample')));
    expect(legalGuidePoints, isNot(contains(6)));
  });

  testWidgets('people have no voice samples', (tester) async {
    final p = (await tester.runAsync(
      () => PeopleStore.instance.add('Dana Lee'),
    ))!;
    await show(tester, const PeopleScreen());
    expect(find.text('Dana Lee'), findsOneWidget);
    expect(
      find.textContaining(RegExp('voice', caseSensitive: false)),
      findsNothing,
    );
    await show(tester, PersonScreen(person: p));
    expect(find.byType(VoiceModelCard), findsNothing);
    expect(
      find.textContaining(RegExp('voice', caseSensitive: false)),
      findsNothing,
    );
  });

  testWidgets('naming speakers never offers to keep a voice', (tester) async {
    final m = Meeting(
      id: 'm2',
      title: 'T',
      createdAt: DateTime(2027),
      audioFile: 'a.wav',
      status: MeetingStatus.done,
      segments: [Segment(speaker: 'A', text: 'Hi', start: 0, end: 5)],
      // From a meeting file made by the full edition.
      speakerPrints: {
        'A': [1, 0],
      },
    );
    await show(tester, SpeakersScreen(meeting: m));
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  test('the announcement says that the text goes to an online AI', () {
    expect(playAnnouncements.keys, unorderedEquals(announcements.keys));
    for (final e in playAnnouncements.entries) {
      expect(announcementFor(e.key), e.value);
      expect(e.value, matches(RegExp('AI|KI|IA')), reason: e.key);
    }
    expect(announcementFor('en'), contains('sent to an online AI service'));
  });

  testWidgets('consent is asked before every recording', (tester) async {
    await show(tester, const ConsentDialog(meetingLang: 'en'));
    expect(find.byKey(const ValueKey('consent_dont_ask')), findsNothing);
    late BuildContext context;
    await show(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    final answer = confirmRecordingConsent(
      context,
      RecordSetup(
        meetingType: 'general',
        meetingLang: 'en',
        outputLang: 'en',
        source: 'mic',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ConsentDialog), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('consent_ok')));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
  });

  testWidgets('settings: no voice or consent switch', (tester) async {
    await show(tester, const SettingsScreen());
    for (final page in ['recording', 'people']) {
      final row = find.byKey(ValueKey('page_$page'));
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('consent_check'), skipOffstage: false),
        findsNothing,
      );
      expect(
        find.textContaining(RegExp('[Vv]oice (sample|model|recog)')),
        findsNothing,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('page_about')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('page_about')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('licenses')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });
}
