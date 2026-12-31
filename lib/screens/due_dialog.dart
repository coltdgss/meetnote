/// A prepared meeting's reminder, opened: what is coming, and one button
/// to record it.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/meeting_alarms.dart';
import '../services/upcoming.dart';
import 'prep_screen.dart' show prepSummary;
import 'schedule_screen.dart';
import 'upcoming_card.dart' show whenLabel;

/// Shown one at a time, however often the reminder is tapped.
String? _shown;

Future<void> showDueMeeting(BuildContext context, MeetingPrep p) async {
  if (_shown == p.id) return;
  _shown = p.id;
  final String? what;
  try {
    what = await showDialog<String>(
      context: context,
      builder: (c) {
        final about = prepSummary(p, empty: '', withName: false);
        return AlertDialog(
          icon: const Icon(Icons.alarm),
          title: Text(p.name.isEmpty ? t('prep_title') : p.name),
          content: Text(
            [
              whenLabel(p.startAt!),
              if (p.location.trim().isNotEmpty) p.location.trim(),
              if (about.isNotEmpty) about,
            ].join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, 'open'),
              child: Text(t('alarm_view')),
            ),
            if (isDue(p, DateTime.now()))
              FilledButton.icon(
                key: const ValueKey('due_record'),
                icon: const Icon(Icons.fiber_manual_record),
                label: Text(t('upcoming_start')),
                onPressed: () => Navigator.pop(c, 'record'),
              ),
          ],
        );
      },
    );
  } finally {
    _shown = null;
  }
  if (what == 'record') {
    MeetingAlarms.instance.toRecord.value = p;
  } else if (what == 'open' && context.mounted) {
    await showScheduleMeeting(context, initial: p);
  }
}
