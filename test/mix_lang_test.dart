import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/local_speech.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/screens/meeting_lang_picker.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _load(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
  final s = Settings.instance
    ..meetingLang = 'auto'
    ..mixLang = 'vi+ja';
  await s.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new install starts on auto detection', () async {
    await _load({});
    expect(Settings.instance.meetingLang, 'auto');
    // Loaded again later, auto stays auto.
    await _load({'mixLang': 'vi+ja', 'uiLang': 'vi'});
    expect(Settings.instance.meetingLang, 'auto');
  });

  test(
    'an earlier install where auto meant Vietnamese-Japanese keeps it',
    () async {
      await _load({'uiLang': 'vi'});
      expect(Settings.instance.meetingLang, 'vi+ja');
    },
  );

  testWidgets('any languages can be picked as the mix', (tester) async {
    await _load({'mixLang': 'vi+ja'});
    String? got;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                got = await pickMeetingLang(context, 'Lang', 'auto'),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // The mix last chosen is one tap away.
    expect(find.text(meetingLangName('vi+ja')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lang-+')));
    await tester.pumpAndSettle();
    // Start from the remembered mix, swap Japanese for English + Español.
    await tester.tap(find.byKey(const ValueKey('mix-ja')));
    await tester.tap(find.byKey(const ValueKey('mix-en')));
    await tester.tap(find.byKey(const ValueKey('mix-es')));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(got, 'vi+en+es');
    expect(Settings.instance.mixLang, 'vi+en+es');
    expect(meetingLangOptions().keys, contains('vi+en+es'));
  });

  testWidgets('a mix of fewer than two cannot be saved', (tester) async {
    await _load({'mixLang': 'vi+ja'});
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => pickMixLangs(context, 'vi+ja'),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mix-ja')));
    await tester.pump();
    final ok = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(ok.onPressed, isNull);
  });

  test('a mix is two or more known languages, kept in picker order', () {
    expect(mixParts('ja+vi'), ['vi', 'ja']);
    expect(mixCode(['en', 'ko', 'vi']), 'vi+en+ko');
    expect(mixCode(['de']), 'de');
    expect(mixCode([]), 'auto');
    expect(isMixLang('vi'), isFalse);
    expect(isMixLang('auto'), isFalse);
    expect(isMixLang('vi+xx'), isFalse);
    expect(spokenParts('es'), ['es']);
    expect(spokenParts('auto'), isEmpty);
    expect(spokenParts('es+pt'), ['es', 'pt']);
    expect(languageOf('vi+ja'), isNull);
  });

  test('speech recognition is told exactly which languages are mixed', () {
    final p = geminiSttPrompt('en+ko+zh', const []);
    expect(p, contains('English, Korean and Mandarin Chinese'));
    expect(p, contains('Traditional Chinese characters'));
    expect(p, isNot(contains('Vietnamese')));
  });

  test('on-device recognition picks a pack that knows the whole mix', () {
    expect(localPackFor('ja+en')!.languages, contains('ja'));
    // No pack has both: the one that detects the language itself.
    expect(localPackFor('vi+ja')!.covers('vi+ja'), isTrue);
  });

  test(
    'switching languages while recording transcribes the whole as a mix',
    () {
      final m = Meeting(
        id: 'x',
        title: 't',
        createdAt: DateTime(2026),
        audioFile: 'audio.wav',
        meetingLang: 'vi+ja',
        langSwitches: const [LangSwitch(at: 60, lang: 'en')],
      );
      expect(m.wholeLang, 'vi+ja+en');
      m.segments = [Segment(speaker: 'A', start: 0, end: 1, text: 'xin chào')];
      expect(
        transcriptForPrompt(m),
        contains('Spoken languages: Vietnamese, Japanese and English'),
      );
      m.langSwitches = const [LangSwitch(at: 60, lang: 'auto')];
      expect(m.wholeLang, 'auto');
    },
  );

  test('meetings can be in languages the interface is not in', () {
    expect(meetingCodes, containsAll(['th', 'fr', 'id', 'ar']));
    expect(languageCodes, isNot(contains('th')));
    expect(meetingCodes.toSet().length, meetingCodes.length);
    expect(mixParts('vi+th'), ['vi', 'th']);
    expect(mixCode(['fr', 'en']), 'en+fr');
    expect(spokenList(['th', 'en']), 'Thai and English');
    for (final l in extraMeetingLanguages) {
      expect(l.geminiLive, contains('-'), reason: l.code);
    }
  });
}
