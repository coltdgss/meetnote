import 'dart:ui';

import 'edition.dart';

/// One language MeetNote supports for the interface, meetings and reports.
class AppLanguage {
  const AppLanguage({
    required this.code,
    required this.native,
    required this.spoken,
    required this.written,
    required this.geminiLive,
    this.sttNote = '',
  });

  /// Code stored in settings and sent to AssemblyAI and Soniox.
  final String code;

  /// Name shown in pickers, in the language itself.
  final String native;

  /// English name of the spoken language, for speech recognition prompts.
  final String spoken;

  /// English name of the written language, for report prompts.
  final String written;

  /// BCP-47 code for Gemini Live input transcription.
  final String geminiLive;

  /// Extra instruction for Gemini speech recognition.
  final String sttNote;
}

/// Supported languages, in the order they appear in pickers.
const List<AppLanguage> appLanguages = [
  AppLanguage(
    code: 'vi',
    native: 'Tiếng Việt',
    spoken: 'Vietnamese',
    written: 'Vietnamese',
    geminiLive: 'vi-VN',
  ),
  AppLanguage(
    code: 'ja',
    native: '日本語',
    spoken: 'Japanese',
    written: 'Japanese',
    geminiLive: 'ja-JP',
  ),
  AppLanguage(
    code: 'en',
    native: 'English',
    spoken: 'English',
    written: 'English',
    geminiLive: 'en-US',
  ),
  AppLanguage(
    code: 'ko',
    native: '한국어',
    spoken: 'Korean',
    written: 'Korean',
    geminiLive: 'ko-KR',
  ),
  AppLanguage(
    code: 'zh',
    native: '繁體中文',
    spoken: 'Mandarin Chinese',
    written: 'Traditional Chinese (Taiwan)',
    // Gemini Live has no Taiwan Mandarin code; the speech is the same.
    geminiLive: 'cmn-Hans-CN',
    sttNote: ' Write the transcript in Traditional Chinese characters.',
  ),
  AppLanguage(
    code: 'de',
    native: 'Deutsch',
    spoken: 'German',
    written: 'German',
    geminiLive: 'de-DE',
  ),
  AppLanguage(
    code: 'es',
    native: 'Español',
    spoken: 'Spanish',
    written: 'Spanish',
    geminiLive: 'es-419',
  ),
  AppLanguage(
    code: 'pt',
    native: 'Português',
    spoken: 'Portuguese',
    written: 'Portuguese',
    geminiLive: 'pt-BR',
  ),
];

/// Languages meetings can be held in besides the interface languages: no
/// translated interface, but speech recognition (cloud and on-device
/// packs) and reports in them. Each is known to Whisper, AssemblyAI,
/// Soniox and Gemini Live (checked 20/12/2026).
const List<AppLanguage> extraMeetingLanguages = [
  AppLanguage(
    code: 'fr',
    native: 'Français',
    spoken: 'French',
    written: 'French',
    geminiLive: 'fr-FR',
  ),
  AppLanguage(
    code: 'it',
    native: 'Italiano',
    spoken: 'Italian',
    written: 'Italian',
    geminiLive: 'it-IT',
  ),
  AppLanguage(
    code: 'ru',
    native: 'Русский',
    spoken: 'Russian',
    written: 'Russian',
    geminiLive: 'ru-RU',
  ),
  AppLanguage(
    code: 'nl',
    native: 'Nederlands',
    spoken: 'Dutch',
    written: 'Dutch',
    geminiLive: 'nl-NL',
  ),
  AppLanguage(
    code: 'pl',
    native: 'Polski',
    spoken: 'Polish',
    written: 'Polish',
    geminiLive: 'pl-PL',
  ),
  AppLanguage(
    code: 'tr',
    native: 'Türkçe',
    spoken: 'Turkish',
    written: 'Turkish',
    geminiLive: 'tr-TR',
  ),
  AppLanguage(
    code: 'uk',
    native: 'Українська',
    spoken: 'Ukrainian',
    written: 'Ukrainian',
    geminiLive: 'uk-UA',
  ),
  AppLanguage(
    code: 'sv',
    native: 'Svenska',
    spoken: 'Swedish',
    written: 'Swedish',
    geminiLive: 'sv-SE',
  ),
  AppLanguage(
    code: 'th',
    native: 'ไทย',
    spoken: 'Thai',
    written: 'Thai',
    geminiLive: 'th-TH',
  ),
  AppLanguage(
    code: 'id',
    native: 'Bahasa Indonesia',
    spoken: 'Indonesian',
    written: 'Indonesian',
    geminiLive: 'id-ID',
  ),
  AppLanguage(
    code: 'ms',
    native: 'Bahasa Melayu',
    spoken: 'Malay',
    written: 'Malay',
    geminiLive: 'ms-MY',
  ),
  AppLanguage(
    code: 'tl',
    native: 'Filipino',
    spoken: 'Filipino (Tagalog)',
    written: 'Filipino',
    geminiLive: 'fil-PH',
  ),
  AppLanguage(
    code: 'hi',
    native: 'हिन्दी',
    spoken: 'Hindi',
    written: 'Hindi',
    geminiLive: 'hi-IN',
  ),
  AppLanguage(
    code: 'bn',
    native: 'বাংলা',
    spoken: 'Bengali',
    written: 'Bengali',
    geminiLive: 'bn-BD',
  ),
  AppLanguage(
    code: 'ar',
    native: 'العربية',
    spoken: 'Arabic',
    written: 'Arabic',
    geminiLive: 'ar-EG',
  ),
  AppLanguage(
    code: 'fa',
    native: 'فارسی',
    spoken: 'Persian',
    written: 'Persian',
    geminiLive: 'fa-IR',
  ),
  AppLanguage(
    code: 'he',
    native: 'עברית',
    spoken: 'Hebrew',
    written: 'Hebrew',
    geminiLive: 'he-IL',
  ),
];

/// Every language a meeting can be held in: the interface languages, then
/// [extraMeetingLanguages].
const List<AppLanguage> meetingLanguages = [
  ...appLanguages,
  ...extraMeetingLanguages,
];

/// Every meeting language code, in picker order.
final List<String> meetingCodes = [for (final l in meetingLanguages) l.code];

/// Meeting-language picker options code -> native name.
Map<String, String> get meetingLanguageOptions => {
  for (final l in meetingLanguages) l.code: l.native,
};

/// Every interface language code.
final List<String> languageCodes = [for (final l in appLanguages) l.code];

/// The language with [code], or null for auto, a mix, both or an unknown
/// code.
AppLanguage? languageOf(String code) {
  for (final l in meetingLanguages) {
    if (l.code == code) return l;
  }
  return null;
}

/// Separator of a mixed meeting language: `vi+ja` means Vietnamese and
/// Japanese, both spoken in the meeting, even inside one sentence.
const mixSeparator = '+';

/// The languages of mixed meeting language [code], in picker order, or
/// empty when [code] is not a mix of at least two known languages.
List<String> mixParts(String? code) {
  if (code == null || !code.contains(mixSeparator)) return const [];
  final parts = code.split(mixSeparator).toSet();
  final known = [
    for (final c in meetingCodes)
      if (parts.contains(c)) c,
  ];
  return known.length >= 2 ? known : const [];
}

/// Whether [code] mixes two or more languages.
bool isMixLang(String? code) => mixParts(code).isNotEmpty;

/// Meeting language for [codes] spoken together: one language alone, a mix
/// of two or more (in picker order), or auto when none is known.
String mixCode(Iterable<String> codes) {
  final set = codes.toSet();
  final known = [
    for (final c in meetingCodes)
      if (set.contains(c)) c,
  ];
  if (known.isEmpty) return 'auto';
  return known.join(mixSeparator);
}

/// Languages of meeting language [code]: one for a single language, the
/// parts of a mix, none for auto.
List<String> spokenParts(String? code) =>
    languageOf(code ?? '') != null ? [code!] : mixParts(code);

/// English names of the languages of a mix, for speech and analysis
/// prompts: "Vietnamese, Japanese and English".
String spokenList(List<String> codes) {
  final names = [for (final c in codes) languageOf(c)!.spoken];
  if (names.length < 2) return names.join();
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// Picker options code -> native name.
Map<String, String> get languageOptions => {
  for (final l in appLanguages) l.code: l.native,
};

/// Flutter locale for an interface language code.
Locale localeOf(String code) => code == 'zh'
    ? const Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hant',
        countryCode: 'TW',
      )
    : Locale(code);

/// Languages of report language [code]: one, the two of a bilingual report
/// (`ja+en`; `both` is Vietnamese + Japanese), or none for `meeting` and
/// unknown codes.
List<String> reportLangs(String? code) =>
    code == 'both' ? const ['vi', 'ja'] : spokenParts(code);

/// Report language for [codes] ticked together. Vietnamese + Japanese keeps
/// its older code, `both`, which saved reports and other devices know.
String reportCode(Iterable<String> codes) {
  final code = mixCode(codes);
  return switch (code) {
    'auto' => 'meeting',
    'vi+ja' => 'both',
    _ => code,
  };
}

/// Whether [code] is a report language: `meeting`, one language or two.
bool isReportLang(String? code) =>
    code == 'meeting' || reportLangs(code).isNotEmpty;

/// Whether a report may be written in [a] and [b] together. The commercial
/// edition keeps to Vietnamese + Japanese until the cost of a second
/// language has been measured.
bool canPair(String a, String b) =>
    !isPlayEdition || (a != b && {'vi', 'ja'}.containsAll([a, b]));

/// The two written languages of a bilingual report, in the order they are
/// written, or null when [outputLang] is not bilingual.
(String, String)? writtenPair(String outputLang) {
  final parts = reportLangs(outputLang);
  return parts.length < 2
      ? null
      : (languageOf(parts[0])!.written, languageOf(parts[1])!.written);
}

/// Written language for a report setting: the first one when bilingual;
/// unknown codes fall back to Vietnamese.
/// `meeting` means the main language spoken in the meeting.
String writtenName(String outputLang) => outputLang == 'meeting'
    ? 'the main language spoken in the meeting'
    : languageOf(reportLangs(outputLang).firstOrNull ?? 'vi')!.written;

/// Report language actually used for a meeting: `meeting` (same as the
/// meeting) becomes the language chosen for that meeting when one was
/// chosen, so the model does not have to guess it; auto keeps `meeting`.
String reportLangFor(String outputLang, String? meetingLang) =>
    outputLang == 'meeting' &&
        meetingLang != null &&
        languageOf(meetingLang) != null
    ? meetingLang
    : switch (reportLangs(outputLang)) {
        // A pair kept from the other edition.
        [final a, final b] when !canPair(a, b) => a,
        _ => outputLang,
      };
