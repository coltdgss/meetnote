import 'dart:ui' show TextDirection;

/// Languages offered for a meeting: every language that at least one way
/// of transcribing in the app can handle (the Vietnamese pack, Dolphin,
/// Qwen3-ASR, or the phone's own recogniser). Each has the locale the
/// phone's recogniser expects.
/// Names are each language's own name, so they read the same whatever the
/// app's display language; [english] is there for searching.
class Lang {
  const Lang(this.code, this.name, this.locale, this.english);
  final String code;
  final String name;
  final String locale;
  final String english;

  /// Whether [query] matches this language's own name, English name or code.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) ||
        english.toLowerCase().contains(q) ||
        code == q;
  }
}

/// The most used ones first, then the rest by English name.
const langs = <Lang>[
  Lang('vi', 'Tiếng Việt', 'vi-VN', 'Vietnamese'),
  Lang('ja', '日本語', 'ja-JP', 'Japanese'),
  Lang('en', 'English', 'en-US', 'English'),
  Lang('zh', '中文（普通话）', 'zh-CN', 'Chinese (Mandarin)'),
  Lang('yue', '粵語', 'zh-HK', 'Cantonese'),
  Lang('ko', '한국어', 'ko-KR', 'Korean'),
  Lang('id', 'Bahasa Indonesia', 'id-ID', 'Indonesian'),
  Lang('th', 'ไทย', 'th-TH', 'Thai'),
  Lang('hi', 'हिन्दी', 'hi-IN', 'Hindi'),
  Lang('ms', 'Bahasa Melayu', 'ms-MY', 'Malay'),
  Lang('fil', 'Filipino', 'fil-PH', 'Filipino'),
  Lang('my', 'မြန်မာ', 'my-MM', 'Burmese'),
  Lang('ne', 'नेपाली', 'ne-NP', 'Nepali'),
  Lang('bn', 'বাংলা', 'bn-IN', 'Bengali'),
  Lang('ur', 'اردو', 'ur-PK', 'Urdu'),
  Lang('uz', 'Oʻzbek', 'uz-UZ', 'Uzbek'),
  Lang('ru', 'Русский', 'ru-RU', 'Russian'),
  Lang('ar', 'العربية', 'ar-SA', 'Arabic'),
  Lang('tr', 'Türkçe', 'tr-TR', 'Turkish'),
  Lang('fr', 'Français', 'fr-FR', 'French'),
  Lang('de', 'Deutsch', 'de-DE', 'German'),
  Lang('es', 'Español', 'es-ES', 'Spanish'),
  Lang('pt', 'Português', 'pt-BR', 'Portuguese'),
  Lang('it', 'Italiano', 'it-IT', 'Italian'),
  Lang('az', 'Azərbaycan', 'az-AZ', 'Azerbaijani'),
  Lang('cs', 'Čeština', 'cs-CZ', 'Czech'),
  Lang('da', 'Dansk', 'da-DK', 'Danish'),
  Lang('el', 'Ελληνικά', 'el-GR', 'Greek'),
  Lang('fa', 'فارسی', 'fa-IR', 'Persian'),
  Lang('fi', 'Suomi', 'fi-FI', 'Finnish'),
  Lang('gu', 'ગુજરાતી', 'gu-IN', 'Gujarati'),
  Lang('hu', 'Magyar', 'hu-HU', 'Hungarian'),
  Lang('jv', 'Basa Jawa', 'jv-ID', 'Javanese'),
  Lang('kk', 'Қазақ тілі', 'kk-KZ', 'Kazakh'),
  Lang('km', 'ខ្មែរ', 'km-KH', 'Khmer'),
  Lang('ky', 'Кыргызча', 'ky-KG', 'Kyrgyz'),
  Lang('lo', 'ລາວ', 'lo-LA', 'Lao'),
  Lang('mk', 'Македонски', 'mk-MK', 'Macedonian'),
  Lang('mn', 'Монгол', 'mn-MN', 'Mongolian'),
  Lang('mr', 'मराठी', 'mr-IN', 'Marathi'),
  Lang('nl', 'Nederlands', 'nl-NL', 'Dutch'),
  Lang('or', 'ଓଡ଼ିଆ', 'or-IN', 'Odia'),
  Lang('pa', 'ਪੰਜਾਬੀ', 'pa-IN', 'Punjabi'),
  Lang('pl', 'Polski', 'pl-PL', 'Polish'),
  Lang('ps', 'پښتو', 'ps-AF', 'Pashto'),
  Lang('ro', 'Română', 'ro-RO', 'Romanian'),
  Lang('si', 'සිංහල', 'si-LK', 'Sinhala'),
  Lang('su', 'Basa Sunda', 'su-ID', 'Sundanese'),
  Lang('sv', 'Svenska', 'sv-SE', 'Swedish'),
  Lang('ta', 'தமிழ்', 'ta-IN', 'Tamil'),
  Lang('te', 'తెలుగు', 'te-IN', 'Telugu'),
  Lang('tg', 'Тоҷикӣ', 'tg-TJ', 'Tajik'),
  Lang('ug', 'ئۇيغۇرچە', 'ug-CN', 'Uyghur'),
];

/// Languages written right to left.
const rtlLanguages = {'ar', 'fa', 'ur', 'ps', 'ug'};

Lang langOf(String code) =>
    langs.firstWhere((l) => l.code == code, orElse: () => langs.first);

final _rtlLetter = RegExp(
  r'[\u0590-\u05FF\u0600-\u06FF\u0700-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]',
);
final _letter = RegExp(r'\p{L}', unicode: true);

/// Whether [text] reads right to left: its first letter is Arabic-script
/// (Arabic, Persian, Urdu, Pashto, Uyghur) or Hebrew. The same rule the
/// phone uses to lay out a paragraph.
bool startsRightToLeft(String text) {
  for (final r in text.runes) {
    final c = String.fromCharCode(r);
    if (_rtlLetter.hasMatch(c)) return true;
    if (_letter.hasMatch(c)) return false;
  }
  return false;
}

/// The direction a piece of the user's own text reads in, whatever the
/// app's display language: a Vietnamese title in the Arabic app stays left
/// to right, so it is cut at its real end.
TextDirection textDirOf(String text) =>
    startsRightToLeft(text) ? TextDirection.rtl : TextDirection.ltr;
