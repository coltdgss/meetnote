/// Languages offered for a meeting, with the locale the phone's own
/// recogniser expects and which app packs can handle them.
/// Names are each language's own name, so they read the same whatever the
/// app's display language.
class Lang {
  const Lang(this.code, this.name, this.locale);
  final String code;
  final String name;
  final String locale;
}

const langs = <Lang>[
  Lang('vi', 'Tiếng Việt', 'vi-VN'),
  Lang('ja', '日本語', 'ja-JP'),
  Lang('en', 'English', 'en-US'),
  Lang('zh', '中文', 'zh-CN'),
  Lang('ko', '한국어', 'ko-KR'),
  Lang('id', 'Bahasa Indonesia', 'id-ID'),
  Lang('th', 'ไทย', 'th-TH'),
  Lang('hi', 'हिन्दी', 'hi-IN'),
  Lang('ms', 'Bahasa Melayu', 'ms-MY'),
  Lang('fil', 'Filipino', 'fil-PH'),
  Lang('my', 'မြန်မာ', 'my-MM'),
  Lang('ne', 'नेपाली', 'ne-NP'),
  Lang('bn', 'বাংলা', 'bn-IN'),
  Lang('ur', 'اردو', 'ur-PK'),
  Lang('uz', 'Oʻzbek', 'uz-UZ'),
  Lang('ru', 'Русский', 'ru-RU'),
  Lang('ar', 'العربية', 'ar-SA'),
  Lang('tr', 'Türkçe', 'tr-TR'),
  Lang('fr', 'Français', 'fr-FR'),
  Lang('de', 'Deutsch', 'de-DE'),
  Lang('es', 'Español', 'es-ES'),
  Lang('pt', 'Português', 'pt-BR'),
  Lang('it', 'Italiano', 'it-IT'),
];

Lang langOf(String code) =>
    langs.firstWhere((l) => l.code == code, orElse: () => langs.first);
