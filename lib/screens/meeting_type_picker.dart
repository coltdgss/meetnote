import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/prompts.dart';
import '../settings.dart';

/// Asks which summary template (kind of meeting) to use. Returns the
/// chosen type, or null when the dialog is closed.
Future<String?> pickMeetingType(BuildContext context, String current) {
  final custom = Settings.instance.customTemplate.trim();
  return showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(t('meeting_type')),
      children: [
        for (final k in meetingTypes)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, k),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                k == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(t('type_$k')),
              subtitle: k == 'custom'
                  ? Text(
                      custom.isEmpty ? t('custom_template_empty') : custom,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    )
                  : null,
            ),
          ),
      ],
    ),
  );
}
