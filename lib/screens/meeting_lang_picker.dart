import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../settings.dart';
import 'lang_board.dart';

/// Name of a meeting language: auto, one language, or a mix such as
/// "Mixed: Tiếng Việt + English".
String meetingLangName(String? code) {
  if (code == null || code == 'auto') return t('lang_auto');
  if (languageOf(code) case final l?) return l.native;
  final mix = mixParts(code);
  if (mix.isEmpty) return code;
  return t('lang_mix')
      .replaceAll('{x}', mix.map((c) => languageOf(c)!.native).join(' + '));
}

/// Spoken-language choices for a meeting: auto, the mix last chosen, [also]
/// (the language in use, when it is another mix), then each language.
Map<String, String> meetingLangOptions({String? also}) {
  final mix = Settings.instance.mixLang;
  return {
    'auto': t('lang_auto'),
    if (isMixLang(mix)) mix: meetingLangName(mix),
    if (isMixLang(also)) also!: meetingLangName(also),
    ...meetingLanguageOptions,
  };
}

/// Asks for the spoken languages of a meeting on the language board, where
/// detecting them can be chosen too. A mix is remembered as the one last
/// chosen. Returns null when closed without a change.
Future<String?> pickMeetingLang(
  BuildContext context,
  String title,
  String current,
) async {
  String? v;
  await showLangBoard(
    context,
    current: current,
    onChanged: (x) => v = x,
    title: title,
    auto: true,
  );
  if (isMixLang(v)) await Settings.instance.set('mixLang', v!);
  return v;
}
