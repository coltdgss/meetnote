import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import 'lang_board.dart';

/// Asks which language a finished document should be in: each language with
/// what it costs (nothing for one [saved] before, one AI request otherwise),
/// or any two languages together. The language it was written in, [from],
/// comes first when [original] is set. Returns null when closed.
Future<String?> pickOutLang(
  BuildContext context, {
  required String title,
  required String from,
  required Set<String> saved,
  bool original = true,
}) async {
  // The commercial edition has one pair, offered as it is.
  const bilingual = isPlayEdition ? 'both' : '+';
  final pick = await showDialog<String>(
    context: context,
    builder: (c) {
      Widget option(String code, IconData icon, String name, String note) =>
          SimpleDialogOption(
            key: ValueKey('out-$code'),
            onPressed: () => Navigator.pop(c, code),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon),
              title: Text(name),
              subtitle: Text(note),
            ),
          );
      return SimpleDialog(
        title: Text(title),
        children: [
          if (original)
            option(
              from,
              Icons.check_circle_outline,
              reportLangName(from),
              t('out_lang_original'),
            ),
          if (!isPlayEdition)
            option(
              bilingual,
              Icons.checklist,
              t('lang_bilingual_pick'),
              t('out_lang_translate'),
            ),
          for (final l in {
            if (isPlayEdition) bilingual,
            ...languageCodes,
            ...saved,
          })
            if (l != from)
              saved.contains(l)
                  ? option(
                      l,
                      Icons.translate,
                      reportLangName(l),
                      t('out_lang_saved'),
                    )
                  : option(
                      l,
                      Icons.auto_awesome_outlined,
                      reportLangName(l),
                      t('out_lang_translate'),
                    ),
        ],
      );
    },
  );
  if (isPlayEdition || pick != bilingual || !context.mounted) return pick;
  return pickReportLang(context, from, title: title, meeting: false);
}
