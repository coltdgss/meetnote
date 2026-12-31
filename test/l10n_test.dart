import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/ai_prompts.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/l10n_en.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/services/ask.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/settings.dart';

Set<String> _placeholders(String s) =>
    RegExp(r'\{[a-z_]+\}').allMatches(s).map((m) => m.group(0)!).toSet();

void main() {
  test('every interface string has an English version', () {
    final missing = [
      for (final k in l10nKeys)
        if (!enStrings.containsKey(k)) k,
    ];
    expect(missing, isEmpty);
    final extra = [
      for (final k in enStrings.keys)
        if (!l10nKeys.contains(k)) k,
    ];
    expect(extra, isEmpty);
  });

  test('every interface language is complete, with the same placeholders', () {
    for (final code in languageCodes) {
      if (code == 'vi' || code == 'ja') continue;
      final map = otherStrings[code];
      expect(map, isNotNull, reason: code);
      final missing = [
        for (final k in l10nKeys)
          if (!map!.containsKey(k)) k,
      ];
      expect(missing, isEmpty, reason: code);
      final extra = [
        for (final k in map!.keys)
          if (!l10nKeys.contains(k)) k,
      ];
      expect(extra, isEmpty, reason: code);
      for (final e in map.entries) {
        expect(
          _placeholders(e.value),
          _placeholders(enStrings[e.key]!),
          reason: '$code ${e.key}',
        );
      }
    }
  });

  test('microphone modes promise no distance', () {
    final s = Settings.instance;
    final distance = RegExp(r'3\s?[–〜~-]\s?5');
    for (final code in languageCodes) {
      s.uiLang = code;
      for (final k in l10nKeys.where((k) => k.startsWith('mic_'))) {
        expect(t(k), isNot(matches(distance)), reason: '$code $k');
      }
    }
    s.uiLang = 'vi';
    expect(t('mic_far'), 'Phòng họp');
  });

  test('t() follows the chosen interface language', () {
    final s = Settings.instance;
    const expected = {
      'vi': 'Cài đặt',
      'ja': '設定',
      'en': 'Settings',
      'ko': '설정',
      'zh': '設定',
      'de': 'Einstellungen',
      'es': 'Ajustes',
      'pt': 'Configurações',
    };
    expect(expected.keys.toSet(), languageCodes.toSet());
    for (final e in expected.entries) {
      s.uiLang = e.key;
      expect(t('settings'), e.value, reason: e.key);
    }
    s.uiLang = 'system';
    expect(Settings.uiLangs, contains(s.effectiveUiLang));
    s.uiLang = 'vi';
  });

  test('Traditional Chinese uses the Taiwan locale', () {
    final l = localeOf('zh');
    expect(l.languageCode, 'zh');
    expect(l.scriptCode, 'Hant');
    expect(l.countryCode, 'TW');
  });

  test('prompts name the chosen meeting and report language', () {
    expect(geminiSttPrompt('ko', const []), contains('in Korean.'));
    expect(
      geminiSttPrompt('zh', const []),
      contains('Traditional Chinese characters'),
    );
    expect(geminiSttPrompt('auto', const []), contains('Detect the languages'));
    expect(analysisSystemPrompt('de'), contains('in German.'));
    expect(
      analysisSystemPrompt('zh'),
      contains('in Traditional Chinese (Taiwan).'),
    );
    expect(
      aiPrompt(aiReports.first, 'es', uiLang: 'es'),
      contains('Idioma del informe: Español.'),
    );
    expect(askSystemPrompt('pt'), contains('Answer in Portuguese.'));
    expect(chunkSystemPrompt('ko'), contains('in Korean'));
    expect(analysisSystemPrompt('vi'), contains('in Vietnamese.'));
    expect(
      analysisSystemPrompt('both'),
      contains('then the same text in Japanese'),
    );
  });

  test('messages for Android never send the user to Windows settings', () {
    final before = Settings.instance.uiLang;
    addTearDown(() => Settings.instance.uiLang = before);
    for (final l in ['vi', 'ja', ...otherStrings.keys]) {
      Settings.instance.uiLang = l;
      for (final k in ['quiet_both_android', 'quiet_system_android']) {
        expect(t(k), isNot(k), reason: '$k in $l');
        expect(t(k), isNot(contains('Windows')), reason: '$k in $l');
      }
    }
  });
}
