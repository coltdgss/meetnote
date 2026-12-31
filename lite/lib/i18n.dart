import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'langs.dart';

/// The app's display language. Each language is one file,
/// assets/i18n/<code>.json, with the same keys as en.json. The display
/// languages are the same as the meeting languages in [langs]. Missing keys
/// fall back to English, then Vietnamese.
class UiLang {
  const UiLang(this.code, this.name, this.english);
  final String code;

  /// The language's own name, as Google Translate lists them.
  final String name;
  final String english;

  /// Text in Vietnamese, Japanese and English is reviewed by people; every
  /// other language is machine translated and waits for a native review
  /// (list in docs/TRANSLATION_REVIEW.md).
  bool get machineTranslated => !reviewedUiLanguages.contains(code);

  bool get rtl => rtlLanguages.contains(code);
}

const reviewedUiLanguages = {'vi', 'ja', 'en'};

final uiLanguages = [
  for (final l in langs) UiLang(l.code, l.name, l.english),
];

UiLang uiLangOf(String code) => uiLanguages.firstWhere(
      (l) => l.code == code,
      orElse: () => uiLanguages.firstWhere((l) => l.code == 'en'),
    );

/// The display language for a phone locale: its language when the app has
/// it (Hong Kong and Macau Chinese read Cantonese), otherwise English.
String uiLanguageFor(String languageCode, {String? countryCode, String? scriptCode}) {
  var c = languageCode.toLowerCase();
  if (c == 'zh' && (countryCode == 'HK' || countryCode == 'MO')) c = 'yue';
  c = switch (c) { 'tl' => 'fil', 'in' => 'id', _ => c };
  return uiLanguages.any((l) => l.code == c) ? c : 'en';
}

class I18n {
  static final current = ValueNotifier<String>('vi');
  static Map<String, String> _map = {};
  static Map<String, String> _en = {};
  static Map<String, String> _vi = {};

  /// The phone's language if the app has it, otherwise English.
  static String deviceLanguage() {
    final l = PlatformDispatcher.instance.locale;
    return uiLanguageFor(
      l.languageCode,
      countryCode: l.countryCode,
      scriptCode: l.scriptCode,
    );
  }

  /// Whether the current display language is written right to left.
  static bool get rtl => rtlLanguages.contains(current.value);

  static Future<Map<String, String>> _read(String code) async {
    try {
      final raw = await rootBundle.loadString('assets/i18n/$code.json');
      return (jsonDecode(raw) as Map).cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  /// Loads [code], or the phone's language when [code] is null or empty.
  static Future<void> load(String? code) async {
    final c = (code == null || code.isEmpty) ? deviceLanguage() : code;
    _vi = _vi.isEmpty ? await _read('vi') : _vi;
    _en = _en.isEmpty ? await _read('en') : _en;
    _map = c == 'vi' ? _vi : (c == 'en' ? _en : await _read(c));
    current.value = c;
  }

  /// For tests.
  @visibleForTesting
  static void setForTest(Map<String, String> m) => _map = m;

  static String t(String key, [Map<String, Object?> args = const {}]) {
    var s = _map[key] ?? _en[key] ?? _vi[key] ?? key;
    args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }
}

/// Translated text for [key]; {name} placeholders are filled from [args].
String t(String key, [Map<String, Object?> args = const {}]) =>
    I18n.t(key, args);
