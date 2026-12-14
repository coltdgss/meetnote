import 'package:shared_preferences/shared_preferences.dart';

/// A ready-made request the user sends to their own AI app with the
/// transcript. The app itself runs no AI.
class PromptTemplate {
  PromptTemplate(this.title, this.text);
  String title;
  String text;
}

final defaultTemplates = [
  PromptTemplate(
    'Tóm tắt',
    'Đây là lời chép một cuộc họp (có giờ và tên người nói). '
        'Hãy tóm tắt các ý chính bằng tiếng Việt, ngắn gọn, theo gạch đầu dòng.',
  ),
  PromptTemplate(
    'Viết biên bản',
    'Đây là lời chép một cuộc họp. Hãy viết biên bản họp bằng tiếng Việt gồm: '
        'thời gian, người tham dự, nội dung đã bàn, quyết định, việc cần làm '
        '(ai làm, hạn khi nào).',
  ),
  PromptTemplate(
    'Việc cần làm',
    'Đây là lời chép một cuộc họp. Hãy liệt kê các việc cần làm, mỗi việc '
        'ghi rõ ai phụ trách và hạn chót nếu có nhắc đến.',
  ),
];

class Prompts {
  static const _k = 'prompt_templates_v1';

  static Future<List<PromptTemplate>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_k);
    if (raw == null || raw.isEmpty) {
      return [for (final t in defaultTemplates) PromptTemplate(t.title, t.text)];
    }
    final out = <PromptTemplate>[];
    for (var i = 0; i + 1 < raw.length; i += 2) {
      out.add(PromptTemplate(raw[i], raw[i + 1]));
    }
    return out;
  }

  static Future<void> save(List<PromptTemplate> list) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_k, [
      for (final t in list) ...[t.title, t.text],
    ]);
  }

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
  }
}
