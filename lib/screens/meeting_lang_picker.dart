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
    ...languageOptions,
  };
}

/// Asks for the spoken language of a meeting, with a last option to mix
/// other languages. Returns null when closed without choosing.
Future<String?> pickMeetingLang(
  BuildContext context,
  String title,
  String current,
) async {
  final options = {
    ...meetingLangOptions(also: current),
    _pickMix: t('lang_mix_other'),
  };
  final v = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        for (final e in options.entries)
          SimpleDialogOption(
            key: ValueKey('lang-${e.key}'),
            onPressed: () => Navigator.pop(c, e.key),
            child: Row(
              children: [
                Icon(
                  e.key == _pickMix
                      ? Icons.add
                      : e.key == current
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(e.value)),
              ],
            ),
          ),
      ],
    ),
  );
  if (v != _pickMix || !context.mounted) return v;
  return pickMixLangs(
    context,
    isMixLang(current) ? current : Settings.instance.mixLang,
  );
}

/// Asks which languages are mixed in the meeting (two or more), starting
/// from [initial]. The mix chosen is remembered and offered first next
/// time. Returns null when cancelled.
Future<String?> pickMixLangs(BuildContext context, String initial) async {
  final picked = {...mixParts(initial)};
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
            const SizedBox(height: 8),
            for (final l in appLanguages)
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
            if (picked.length < 2)
              Text(
                t('lang_mix_need'),
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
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
