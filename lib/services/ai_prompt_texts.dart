import 'ai_prompts_de.dart';
import 'ai_prompts_es.dart';
import 'ai_prompts_fr.dart';
import 'ai_prompts_id.dart';
import 'ai_prompts_it.dart';
import 'ai_prompts_ja.dart';
import 'ai_prompts_ko.dart';
import 'ai_prompts_nl.dart';
import 'ai_prompts_pl.dart';
import 'ai_prompts_pt.dart';
import 'ai_prompts_sv.dart';
import 'ai_prompts_tr.dart';
import 'ai_prompts_zh.dart';

/// The report prompts of ai_prompts.dart in one interface language other
/// than Vietnamese and English, which stand in ai_prompts.dart itself.
class PromptTexts {
  const PromptTexts({
    required this.frame,
    required this.langLabel,
    required this.pair,
    required this.meetingLang,
    required this.pageA3,
    required this.pageA4,
    required this.stamp,
    required this.mark,
    required this.ownRole,
    required this.ownDoc,
    required this.reports,
  });

  /// The whole prompt, with `{role}`, `{doc}`, `{langLine}`, `{sections}`,
  /// `{rule}`, `{page}`, `{stamp}` and `{mark}` to fill in.
  final String frame;

  /// What stands before the report language.
  final String langLabel;

  /// A report in two languages, `{a}` and `{b}`.
  final String pair;

  /// "The main language of the meeting".
  final String meetingLang;

  final String pageA3, pageA4;

  /// The line that asks for empty signature boxes.
  final String stamp;

  /// The line that asks for the MeetNote mark, with `{site}` and `{url}`.
  final String mark;

  /// Role and document of the user's own template.
  final String ownRole, ownDoc;

  /// By report id, for every report in ai_prompts.dart.
  final Map<String, PromptText> reports;
}

/// One kind of report: the same parts, in the same order, as in
/// ai_prompts.dart.
class PromptText {
  const PromptText(this.role, this.doc, this.sections, [this.rule]);
  final String role, doc;
  final List<String> sections;
  final String? rule;
}

/// By interface language.
const promptTexts = <String, PromptTexts>{
  'ja': jaPrompts,
  'ko': koPrompts,
  'zh': zhPrompts,
  'de': dePrompts,
  'es': esPrompts,
  'pt': ptPrompts,
  'fr': frPrompts,
  'it': itPrompts,
  'id': idPrompts,
  'nl': nlPrompts,
  'pl': plPrompts,
  'tr': trPrompts,
  'sv': svPrompts,
};
