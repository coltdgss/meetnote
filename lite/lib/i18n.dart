import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's display language. Each language is one file,
/// assets/i18n/<code>.json, with the same keys as vi.json. Adding a
/// language means adding its file and a line in [uiLanguages]; no code
/// changes. Missing keys fall back to English, then Vietnamese.
class UiLang {
  const UiLang(this.code, this.name);
  final String code;

  /// The language's own name, as Google Translate lists them.
  final String name;
}

const uiLanguages = [
  UiLang('vi', 'Tiếng Việt'),
  UiLang('ja', '日本語'),
  UiLang('en', 'English'),
];

class I18n {
  static final current = ValueNotifier<String>('vi');
  static Map<String, String> _map = {};
  static Map<String, String> _en = {};
  static Map<String, String> _vi = {};

  /// The phone's language if the app has it, otherwise English.
  static String deviceLanguage() {
    final code = PlatformDispatcher.instance.locale.languageCode;
    return uiLanguages.any((l) => l.code == code) ? code : 'en';
  }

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
