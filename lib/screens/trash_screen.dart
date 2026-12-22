/// Deleted meetings, kept on this device for [trashDays] days: put one
/// back, or remove it for good.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/sync.dart';
import '../storage.dart';
import 'sync_screen.dart' show fmtBytes;
import 'widgets.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  final _store = MeetingStore.instance;
  List<TrashEntry>? _items;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var items = <TrashEntry>[];
    try {
      await _store.purgeTrash();
      items = await _store.trashed();
    } catch (e) {
      debugPrint('trash not read: $e');
    }
    if (mounted) setState(() => _items = items);
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Runs one change at a time, then reads the trash again. Says [failed]
  /// when it did not work.
  Future<void> _change(
    Future<void> Function() work, {
    String? done,
    required String failed,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      if (done != null) _say(done);
    } catch (e) {
      debugPrint('trash: $e');
      _say(failed);
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _restore(TrashEntry e) => _change(
    () => _store.restoreFromTrash(e.id),
    done: t('trash_restored'),
    failed: t('trash_restore_failed'),
  );

  Future<void> _deleteNow(TrashEntry e) async {
    final ok = await confirmAction(
      context,
      t('trash_delete_now_confirm'),
      action: t('trash_delete_now'),
      destructive: true,
    );
    if (!ok) return;
    await _change(
      () => _store.deleteFromTrash(e.id),
      failed: t('trash_failed'),
    );
  }

  Future<void> _empty() async {
    final items = _items ?? const <TrashEntry>[];
    final bytes = items.fold(0, (sum, e) => sum + e.bytes);
    final ok = await confirmAction(
      context,
      t('trash_empty_confirm')
          .replaceAll('{n}', '${items.length}')
          .replaceAll('{size}', fmtBytes(bytes)),
      action: t('trash_empty'),
      destructive: true,
    );
    if (!ok) return;
    await _change(() async {
      for (final e in items) {
        await _store.deleteFromTrash(e.id);
      }
    }, failed: t('trash_failed'));
  }

  Widget _tile(TrashEntry e) {
    final m = e.meeting;
    final onDrive = m != null && SyncService.instance.isOffloaded(m);
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(
          m?.title ?? t('trash_unreadable'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (m != null) fmtDate(m.createdAt),
            fmtBytes(e.bytes),
            t('trash_days_left')
                .replaceAll('{n}', '${e.daysLeft(DateTime.now())}'),
            if (e.bySync) t('trash_by_sync'),
            if (onDrive)
              t('audio_on_drive')
            else if (!e.hasAudio)
              t('trash_no_audio'),
          ].join(' · '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Without its data it would not show in the list.
            if (m != null)
              IconButton(
                tooltip: t('restore'),
                icon: const Icon(Icons.restore_from_trash_outlined),
                onPressed: _busy ? null : () => _restore(e),
              ),
            IconButton(
              tooltip: t('trash_delete_now'),
              icon: const Icon(Icons.delete_forever_outlined),
              onPressed: _busy ? null : () => _deleteNow(e),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('trash')),
        actions: [
          if (items != null && items.isNotEmpty)
            IconButton(
              tooltip: t('trash_empty'),
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _busy ? null : _empty,
            ),
        ],
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : Readable(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    t('trash_hint').replaceAll('{d}', '$trashDays'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: Text(t('trash_empty_list'))),
                    ),
                  for (final e in items) _tile(e),
                ],
              ),
            ),
    );
  }
}
