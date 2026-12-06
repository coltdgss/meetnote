import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/l10n_en.dart';
import 'package:meetnote/settings.dart';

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

  test('t() follows the chosen interface language', () {
    final s = Settings.instance;
    s.uiLang = 'vi';
    expect(t('settings'), 'Cài đặt');
    s.uiLang = 'ja';
    expect(t('settings'), '設定');
    s.uiLang = 'en';
    expect(t('settings'), 'Settings');
    s.uiLang = 'system';
    expect(Settings.uiLangs, contains(s.effectiveUiLang));
    s.uiLang = 'vi';
  });
}
