/// The instructions of a report as this user has them: their own edited
/// text where there is one, else the ready-made one.
library;

import '../settings.dart';
import 'ai_prompts.dart';
import 'export_mark.dart';

/// The user's own template is edited in Settings, not as a prompt.
bool promptEdited(AiReport r) =>
    r.id != customReportId && Settings.instance.aiPrompts.containsKey(r.id);

/// The ready-made instructions for [r], in the report language [lang].
String originalPrompt(AiReport r, String lang) => aiPrompt(
  r,
  lang,
  uiLang: Settings.instance.effectiveUiLang,
  mark: exportMarkOn,
);

/// The instructions to send for [r].
String promptFor(AiReport r, String lang) => promptEdited(r)
    ? unpackPrompt(
        Settings.instance.aiPrompts[r.id]!,
        lang,
        uiLang: Settings.instance.effectiveUiLang,
        mark: exportMarkOn,
      )
    : originalPrompt(r, lang);

/// Keeps [text], as edited while it was shown for [lang]. Nothing, or the
/// original again, forgets the edit.
Future<void> savePrompt(AiReport r, String lang, String text) {
  final s = Settings.instance;
  final own = text.trim();
  final next = {...s.aiPrompts}..remove(r.id);
  if (own.isNotEmpty && own != originalPrompt(r, lang).trim()) {
    next[r.id] = packPrompt(own, lang, uiLang: s.effectiveUiLang);
  }
  return s.setAiPrompts(next);
}
