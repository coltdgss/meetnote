import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../settings.dart';

/// Option that opens the mix picker instead of choosing a language; no
/// language code can be this.
const _pickMix = '+';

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

/// Asks for the spoken language of a meeting, with a last option to mix
/// other languages. Returns null when closed without choosing.
Future<String?> pickMeetingLang(
  BuildContext context,
  String title,
  String current,
) async {
  // Auto and mixes, then the option to mix others (near the top so it is
  // found without scrolling), then the languages: the interface ones
  // first, the meeting-only ones under their own heading.
  final all = meetingLangOptions(also: current);
  final top = {
    for (final e in all.entries)
      if (languageOf(e.key) == null) e.key: e.value,
    _pickMix: t('lang_mix_other'),
  };
  final main = {for (final l in appLanguages) l.code: l.native};
  final other = {for (final l in extraMeetingLanguages) l.code: l.native};
  final v = await showDialog<String>(
    context: context,
    builder: (c) {
      Widget option(String code, String label) => SimpleDialogOption(
        key: ValueKey('lang-$code'),
        onPressed: () => Navigator.pop(c, code),
        child: Row(
          children: [
            Icon(
              code == _pickMix
                  ? Icons.add
                  : code == current
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(label)),
          ],
        ),
      );
      return SimpleDialog(
        title: Text(title),
        children: [
          for (final e in top.entries) option(e.key, e.value),
          const Divider(),
          for (final e in main.entries) option(e.key, e.value),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text(
              t('lang_more_meeting'),
              style: Theme.of(c).textTheme.labelMedium
                  ?.copyWith(color: Theme.of(c).colorScheme.primary),
            ),
          ),
          for (final e in other.entries) option(e.key, e.value),
        ],
      );
    },
  );
  if (v != _pickMix || !context.mounted) return v;
  // Ticked to begin with: the mix last chosen, unless the meeting is in a
  // language outside it, which then only needs its second one.
  final mix = Settings.instance.mixLang;
  return pickMixLangs(
    context,
    isMixLang(current) ||
            (languageOf(current) != null && !mixParts(mix).contains(current))
        ? current
        : mix,
  );
}

/// Asks which languages are mixed in the meeting (two or more), starting
/// from [initial]. The mix chosen is remembered and offered first next
/// time. Returns null when cancelled.
Future<String?> pickMixLangs(BuildContext context, String initial) async {
  final picked = {...spokenParts(initial)};
  final v = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(t('lang_mix_title')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('lang_mix_hint'), style: Theme.of(c).textTheme.bodySmall),
            if (picked.length < 2)
              Text(
                t('lang_mix_need'),
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
            const SizedBox(height: 8),
            for (final l in meetingLanguages) ...[
              if (l == extraMeetingLanguages.first)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    t('lang_more_meeting'),
                    style: Theme.of(c).textTheme.labelMedium
                        ?.copyWith(color: Theme.of(c).colorScheme.primary),
                  ),
                ),
              CheckboxListTile(
                key: ValueKey('mix-${l.code}'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: picked.contains(l.code),
                title: Text(l.native),
                onChanged: (on) => set(
                  () => on == true ? picked.add(l.code) : picked.remove(l.code),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: picked.length < 2
                ? null
                : () => Navigator.pop(c, mixCode(picked)),
            child: Text(t('ok')),
          ),
        ],
      ),
    ),
  );
  if (v != null) await Settings.instance.set('mixLang', v);
  return v;
}
