import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';

/// A ready-made request the user sends to their own AI app with the
/// transcript. The app itself runs no AI.
class PromptTemplate {
  PromptTemplate(this.title, this.text);
  String title;
  String text;
}

/// The ready-made templates, in the display language. The user's own edits
/// are saved as they wrote them.
List<PromptTemplate> defaultTemplates() => [
      PromptTemplate(t('prompt.summary.title'), t('prompt.summary.text')),
      PromptTemplate(t('prompt.minutes.title'), t('prompt.minutes.text')),
      PromptTemplate(t('prompt.todo.title'), t('prompt.todo.text')),
    ];

class Prompts {
  static const _k = 'prompt_templates_v1';

  static Future<List<PromptTemplate>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_k);
    if (raw == null || raw.isEmpty) {
      return defaultTemplates();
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
      for (final x in list) ...[x.title, x.text],
    ]);
  }

  static Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
  }
}
