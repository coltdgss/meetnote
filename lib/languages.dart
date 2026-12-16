import 'dart:ui';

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

/// Every supported language code.
final List<String> languageCodes = [for (final l in appLanguages) l.code];

/// The language with [code], or null for auto, both or an unknown code.
AppLanguage? languageOf(String code) {
  for (final l in appLanguages) {
    if (l.code == code) return l;
  }
  return null;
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

/// Written language for a report setting (`both` means Vietnamese +
/// Japanese); unknown codes fall back to Vietnamese.
/// `meeting` means the main language spoken in the meeting.
String writtenName(String outputLang) => outputLang == 'meeting'
    ? 'the main language spoken in the meeting'
    : (languageOf(outputLang) ?? appLanguages.first).written;

/// Report language actually used for a meeting: `meeting` (same as the
/// meeting) becomes the language chosen for that meeting when one was
/// chosen, so the model does not have to guess it; auto keeps `meeting`.
String reportLangFor(String outputLang, String? meetingLang) =>
    outputLang == 'meeting' &&
        meetingLang != null &&
        languageOf(meetingLang) != null
    ? meetingLang
    : outputLang;
