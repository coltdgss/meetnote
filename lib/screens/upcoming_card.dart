/// "Coming up" on the home screen: the meeting prepared for now, with a
/// big Start button, and the next ones. Also fetches the language packs
/// the next two days' meetings need, so they are ready in time.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/local_speech.dart';
import '../services/prep_store.dart';
import '../services/upcoming.dart';
import 'meeting_lang_picker.dart';
import 'prep_list_screen.dart';
import 'ready_tips.dart';
import 'schedule_screen.dart';
import 'widgets.dart' show fmtClock;

/// "Hôm nay 14:00", "Ngày mai 09:30" or "23/12 14:00".
String whenLabel(DateTime at, [DateTime? now]) {
  now ??= DateTime.now();
  // In UTC, where every day has 24 hours: the day clocks go forward has 23.
  final day = DateTime.utc(at.year, at.month, at.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final diff = day.difference(today).inDays;
  final time = fmtClock(at);
  if (diff == 0) return t('upcoming_today').replaceAll('{time}', time);
  if (diff == 1) return t('upcoming_tomorrow').replaceAll('{time}', time);
  return '${at.day.toString().padLeft(2, '0')}/'
      '${at.month.toString().padLeft(2, '0')} $time';
}

/// One line on the pack a prepared meeting needs: ready, coming, or
/// waiting for Wi-Fi. Empty when none is needed (online transcription).
String packLine(MeetingPrep p) {
  if (p.meetingLang.isEmpty) return '';
  final packs = LocalPacks.instance;
  final pack = localPackFor(p.meetingLang, packs.installed);
  if (pack == null) return '';
  if (packs.installed.contains(pack.id)) {
    return t('sched_pack_ready').replaceAll('{pack}', pack.name);
  }
  if (missingPackFor(p.meetingLang) == null) return '';
  if (packs.downloading[pack.id] case final f?) {
    return '${t('pack_auto_dl').replaceAll('{pack}', pack.name)} '
        '${(f * 100).round()}%';
  }
  return t('sched_pack_wait')
      .replaceAll('{pack}', pack.name)
      .replaceAll('{mb}', '${(pack.downloadBytes / 1e6).round()}');
}

class UpcomingCard extends StatefulWidget {
  const UpcomingCard({super.key, required this.onStart, required this.onOpen});

  /// Records the prepared meeting now.
  final void Function(MeetingPrep p) onStart;

  /// Opens a prepared meeting to change it.
  final void Function(MeetingPrep p) onOpen;

  @override
  State<UpcomingCard> createState() => _UpcomingCardState();
}

class _UpcomingCardState extends State<UpcomingCard> {
  final _store = PrepStore.instance;
  Timer? _tick;

  /// Packs are fetched once per app run.
  static bool _fetched = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    LocalPacks.instance.addListener(_changed);
    // "Due now" changes with the clock.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _changed());
    unawaited(_start());
  }

  Future<void> _start() async {
    await _store.load();
    _changed();
    if (_fetched) return;
    _fetched = true;
    for (final lang in langsAhead(_store.preps, DateTime.now())) {
      await prefetchPackFor(lang);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    LocalPacks.instance.removeListener(_changed);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final due = duePrep(_store.preps, now);
    final next = [
      for (final p in upcomingPreps(
        _store.preps,
        now,
        ahead: const Duration(days: 7),
      ))
        if (p != due) p,
    ].take(due == null ? 2 : 1).toList();
    if (due == null && next.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (due != null)
          Card(
            key: const ValueKey('upcoming_due'),
            margin: const EdgeInsets.only(top: 4, bottom: 4),
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.event_available, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${t('upcoming_now')} · ${fmtClock(due.startAt!)}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: t('sched_edit'),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => widget.onOpen(due),
                      ),
                    ],
                  ),
                  Text(
                    due.name.isEmpty ? t('prep_title') : due.name,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(_details(due), style: theme.textTheme.bodySmall),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey('upcoming_start'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: const Icon(Icons.fiber_manual_record),
                    label: Text(t('upcoming_start')),
                    onPressed: () => widget.onStart(due),
                  ),
                ],
              ),
            ),
          ),
        for (final p in next)
          Card.outlined(
            margin: const EdgeInsets.only(top: 4, bottom: 4),
            child: ListTile(
              dense: true,
              leading: Icon(Icons.event_note_outlined, color: scheme.primary),
              title: Text(
                '${t('upcoming_title')}: '
                '${p.name.isEmpty ? t('prep_title') : p.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${whenLabel(p.startAt!, now)} · ${_details(p)}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onOpen(p),
            ),
          ),
      ],
    );
  }

  String _details(MeetingPrep p) => [
    if (p.meetingLang.isNotEmpty) meetingLangName(p.meetingLang),
    if (p.peopleCount > 0)
      t('roster_people').replaceAll('{n}', '${p.peopleCount}'),
    if (packLine(p) case final l when l.isNotEmpty) l,
  ].join(' · ');
}

/// "Prepare a meeting" on the home screen: opens the form, or the list of
/// what was prepared before.
class PrepareTile extends StatelessWidget {
  const PrepareTile({super.key});

  @override
  Widget build(BuildContext context) => Card.outlined(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      key: const ValueKey('home_prepare'),
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Icon(
        Icons.fact_check_outlined,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text(t('prep_title')),
      subtitle: Text(t('prep_home_hint')),
      trailing: ListenableBuilder(
        listenable: PrepStore.instance,
        builder: (context, _) => PrepStore.instance.preps.isEmpty
            ? const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Icon(Icons.chevron_right),
              )
            : IconButton(
                key: const ValueKey('home_prepared'),
                tooltip: t('prep_open_saved'),
                icon: const Icon(Icons.list_alt),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PrepListScreen()),
                ),
              ),
      ),
      onTap: () => showScheduleMeeting(context, prepare: true),
    ),
  );
}
