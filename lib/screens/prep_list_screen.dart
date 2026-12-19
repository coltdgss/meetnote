/// Preparations saved ahead of time: drafts for upcoming meetings and
/// templates for meetings that repeat.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/prep_store.dart';
import 'prep_screen.dart';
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
    _store.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _edit(MeetingPrep? p) async {
    final edited = await showMeetingPrep(context, p?.copy() ?? MeetingPrep());
    if (edited == null || !mounted) return;
    if (edited.name.trim().isEmpty) {
      edited.name = p?.name ?? '';
    }
    if (edited.name.trim().isEmpty && edited.isEmpty) return;
    await _store.save(edited);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = _store.preps;
    return Scaffold(
      appBar: AppBar(title: Text(t('prep_title'))),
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
                    t('prep_list_hint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Column(
                        children: [
                          Icon(
                            Icons.fact_check_outlined,
                            size: 56,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(t('prep_no_saved')),
                        ],
                      ),
                    ),
                  for (final p in list)
                    Card.outlined(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primaryContainer,
                          foregroundColor: theme.colorScheme.onPrimaryContainer,
                          child: const Icon(Icons.event_note_outlined),
                        ),
                        title: Text(p.name.isEmpty ? t('prep_title') : p.name),
                        subtitle: Text(
                          prepSummary(p, empty: '—', withName: false),
                        ),
                        trailing: IconButton(
                          tooltip: t('delete'),
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await _store.delete(p.id);
                            if (mounted) setState(() {});
                          },
                        ),
                        onTap: () => _edit(p),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
