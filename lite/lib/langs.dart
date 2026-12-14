/// Languages offered for a meeting, with the locale the phone's own
/// recogniser expects and which app packs can handle them.
class Lang {
  const Lang(this.code, this.name, this.locale);
  final String code;
  final String name;
  final String locale;
}

const langs = <Lang>[
  Lang('vi', 'Tiếng Việt', 'vi-VN'),
  Lang('ja', 'Tiếng Nhật', 'ja-JP'),
  Lang('en', 'Tiếng Anh', 'en-US'),
  Lang('zh', 'Tiếng Trung', 'zh-CN'),
  Lang('ko', 'Tiếng Hàn', 'ko-KR'),
  Lang('id', 'Tiếng Indonesia', 'id-ID'),
  Lang('th', 'Tiếng Thái', 'th-TH'),
  Lang('hi', 'Tiếng Hindi', 'hi-IN'),
  Lang('ms', 'Tiếng Mã Lai', 'ms-MY'),
  Lang('fil', 'Tiếng Philippines', 'fil-PH'),
  Lang('my', 'Tiếng Miến Điện', 'my-MM'),
  Lang('ne', 'Tiếng Nepal', 'ne-NP'),
  Lang('bn', 'Tiếng Bengal', 'bn-IN'),
  Lang('ur', 'Tiếng Urdu', 'ur-PK'),
  Lang('uz', 'Tiếng Uzbek', 'uz-UZ'),
  Lang('ru', 'Tiếng Nga', 'ru-RU'),
  Lang('ar', 'Tiếng Ả Rập', 'ar-SA'),
  Lang('tr', 'Tiếng Thổ Nhĩ Kỳ', 'tr-TR'),
  Lang('fr', 'Tiếng Pháp', 'fr-FR'),
  Lang('de', 'Tiếng Đức', 'de-DE'),
  Lang('es', 'Tiếng Tây Ban Nha', 'es-ES'),
  Lang('pt', 'Tiếng Bồ Đào Nha', 'pt-BR'),
  Lang('it', 'Tiếng Ý', 'it-IT'),
];

Lang langOf(String code) =>
    langs.firstWhere((l) => l.code == code, orElse: () => langs.first);
