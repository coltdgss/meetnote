import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/voice_scripts.dart';

void main() {
  test('every language has several passages to read', () {
    for (final lang in const ['vi', 'ja', 'en']) {
      expect(voiceScripts[lang]!.length, greaterThanOrEqualTo(3));
      for (final p in voiceScripts[lang]!) {
        expect(p.trim(), isNotEmpty);
      }
    }
  });

  test('the passage language follows the meeting language first', () {
    expect(defaultScriptLang('ja', 'vi'), 'ja');
    expect(defaultScriptLang('auto', 'en'), 'en');
    expect(defaultScriptLang('auto', 'system'), 'vi');
  });
}
