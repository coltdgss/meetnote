/// Display languages the app does not have yet: which ones a user can ask
/// for, and whether the phone itself uses one of them. The server counts the
/// requests by language (server/src/languages.ts), so the next translations
/// go where people are waiting.
library;

import 'package:flutter/widgets.dart';

import '../languages.dart';
import '../settings.dart';

/// Code -> the language's own name. Same codes as the server accepts, with
/// a script only where the app has the language in another one.
const requestableLanguages = <String, String>{
  'af': 'Afrikaans',
  'sq': 'Shqip',
  'am': 'አማርኛ',
  'ar': 'العربية',
  'hy': 'Հայերեն',
  'az': 'Azərbaycanca',
  'eu': 'Euskara',
  'be': 'Беларуская',
  'bn': 'বাংলা',
  'bs': 'Bosanski',
  'bg': 'Български',
  'my': 'မြန်မာ',
  'ca': 'Català',
  'zh-Hans': '简体中文',
  'hr': 'Hrvatski',
  'cs': 'Čeština',
  'da': 'Dansk',
  'et': 'Eesti',
  'fil': 'Filipino',
  'fi': 'Suomi',
  'gl': 'Galego',
  'ka': 'ქართული',
  'el': 'Ελληνικά',
  'gu': 'ગુજરાતી',
  'he': 'עברית',
  'hi': 'हिन्दी',
  'hu': 'Magyar',
  'is': 'Íslenska',
  'kn': 'ಕನ್ನಡ',
  'kk': 'Қазақ тілі',
  'km': 'ខ្មែរ',
  'ky': 'Кыргызча',
  'lo': 'ລາວ',
  'lv': 'Latviešu',
  'lt': 'Lietuvių',
  'mk': 'Македонски',
  'ms': 'Bahasa Melayu',
  'ml': 'മലയാളം',
  'mr': 'मराठी',
  'mn': 'Монгол',
  'ne': 'नेपाली',
  'no': 'Norsk',
  'fa': 'فارسی',
  'pa': 'ਪੰਜਾਬੀ',
  'ro': 'Română',
  'ru': 'Русский',
  'sr': 'Српски',
  'si': 'සිංහල',
  'sk': 'Slovenčina',
  'sl': 'Slovenščina',
  'sw': 'Kiswahili',
  'ta': 'தமிழ்',
  'te': 'తెలుగు',
  'th': 'ไทย',
  'uk': 'Українська',
  'ur': 'اردو',
  'uz': 'O‘zbekcha',
  'zu': 'IsiZulu',
};

/// English names of the same languages, to find one whose script the user
/// cannot type here.
const requestableEnglish = <String, String>{
  'af': 'Afrikaans', 'sq': 'Albanian', 'am': 'Amharic', 'ar': 'Arabic', //
  'hy': 'Armenian', 'az': 'Azerbaijani', 'eu': 'Basque', 'be': 'Belarusian',
  'bn': 'Bengali', 'bs': 'Bosnian', 'bg': 'Bulgarian', 'my': 'Burmese',
  'ca': 'Catalan', 'zh-Hans': 'Chinese Simplified', 'hr': 'Croatian',
  'cs': 'Czech', 'da': 'Danish', 'et': 'Estonian', 'fil': 'Tagalog',
  'fi': 'Finnish', 'gl': 'Galician', 'ka': 'Georgian', 'el': 'Greek',
  'gu': 'Gujarati', 'he': 'Hebrew', 'hi': 'Hindi', 'hu': 'Hungarian',
  'is': 'Icelandic', 'kn': 'Kannada', 'kk': 'Kazakh', 'km': 'Khmer',
  'ky': 'Kyrgyz', 'lo': 'Lao', 'lv': 'Latvian', 'lt': 'Lithuanian',
  'mk': 'Macedonian', 'ms': 'Malay', 'ml': 'Malayalam', 'mr': 'Marathi',
  'mn': 'Mongolian', 'ne': 'Nepali', 'no': 'Norwegian', 'fa': 'Persian Farsi',
  'pa': 'Punjabi', 'ro': 'Romanian', 'ru': 'Russian', 'sr': 'Serbian',
  'si': 'Sinhala', 'sk': 'Slovak', 'sl': 'Slovenian', 'sw': 'Swahili',
  'ta': 'Tamil', 'te': 'Telugu', 'th': 'Thai', 'uk': 'Ukrainian',
  'ur': 'Urdu', 'uz': 'Uzbek', 'zu': 'Zulu',
};

/// The language of [phone] when the app cannot be shown in it, or null.
/// Simplified Chinese counts: the app's Chinese is Traditional.
String? missingLanguage(Locale phone) {
  final code = switch (phone.languageCode) {
    'nb' || 'nn' => 'no',
    'tl' => 'fil',
    'iw' => 'he',
    'zh' =>
      phone.scriptCode == 'Hans' ||
              (phone.scriptCode == null &&
                  const {'CN', 'SG', 'MY'}.contains(phone.countryCode))
          ? 'zh-Hans'
          : 'zh',
    final c => c,
  };
  return !languageCodes.contains(code) && requestableLanguages.containsKey(code)
      ? code
      : null;
}

/// The phone's first language; through the binding, so tests can set it.
Locale get phoneLocale => WidgetsBinding.instance.platformDispatcher.locale;

/// The phone's own language when the app follows the phone but lacks it.
String? missingPhoneLanguage() =>
    Settings.instance.uiLang == 'system' ? missingLanguage(phoneLocale) : null;
