/// Meetings prepared ahead: the ones coming up (with a time), then saved
/// preparations to use again for meetings that repeat.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../screens/meeting_lang_picker.dart';
import '../services/prep_store.dart';
import '../services/upcoming.dart';
import 'prep_screen.dart';
import 'schedule_screen.dart';
import 'upcoming_card.dart';
import 'widgets.dart';

class PrepListScreen extends StatefulWidget {
  const PrepListScreen({super.key});

  @override
  State<PrepListScreen> createState() => _PrepListScreenState();
}

class _PrepListScreenState extends State<PrepListScreen> {
  final _store = PrepStore.instance;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _store.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    super.dispose();
  }

  Future<void> _edit(MeetingPrep? p) async {
    await showScheduleMeeting(context, initial: p, prepare: true);
    if (mounted) setState(() {});
  }

  /// A new meeting from a saved preparation: its content and choices,
  /// a new time.
  Future<void> _scheduleFrom(MeetingPrep p) async {
    final c = p.copy()
      ..id = ''
      ..usedAt = null
      ..startAt = nextSlot(DateTime.now());
    await showScheduleMeeting(context, initial: c);
    if (mounted) setState(() {});
  }

  Widget _tile(MeetingPrep p, {required bool coming}) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final due = isDue(p, now);
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      color: due ? theme.colorScheme.primaryContainer : null,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          child: Icon(
            coming ? Icons.event_available : Icons.event_note_outlined,
          ),
        ),
        title: Text(p.name.isEmpty ? t('prep_title') : p.name),
        subtitle: Text(
          [
            if (coming) whenLabel(p.startAt!, now),
            if (p.meetingLang.isNotEmpty) meetingLangName(p.meetingLang),
            prepSummary(p, empty: '', withName: false),
            if (coming) packLine(p),
          ].where((x) => x.isNotEmpty).join(' · '),
        ),
        trailing: coming
            ? null
            : IconButton(
                tooltip: t('sched_again'),
                icon: const Icon(Icons.more_time),
                onPressed: () => _scheduleFrom(p),
              ),
        onTap: () => _edit(p),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final coming = upcomingPreps(
      _store.preps,
      now,
      ahead: const Duration(days: 3650),
    );
    final saved = [
      for (final p in _store.preps)
        if (!coming.contains(p)) p,
    ];
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return Scaffold(
      appBar: AppBar(title: Text(t('sched_title'))),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(t('prep_new')),
        onPressed: () => _edit(null),
      ),
      body: Readable(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Text(
                    t('sched_hint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (coming.isEmpty && saved.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Column(
                        children: [
                          Icon(
                            Icons.edit_calendar_outlined,
                            size: 56,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(t('prep_no_saved')),
                        ],
                      ),
                    ),
                  if (coming.isNotEmpty) header(t('prep_list_upcoming')),
                  for (final p in coming) _tile(p, coming: true),
                  if (saved.isNotEmpty) header(t('prep_list_saved')),
                  for (final p in saved) _tile(p, coming: false),
                ],
              ),
      ),
    );
  }
}
