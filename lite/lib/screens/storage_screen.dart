import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../models.dart';
import '../packs.dart';
import '../store.dart';

/// Cleanup is always the user's choice: nothing here runs by itself, every
/// delete lists the exact files first, and meetings go to a 30-day trash.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});
  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

enum _Sort { size, age }

class _StorageScreenState extends State<StorageScreen> {
  List<Meeting> _meetings = [];
  List<Meeting> _trash = [];
  final Map<String, int> _total = {};
  final Map<String, int> _audio = {};
  final Set<String> _sel = {};
  _Sort _sort = _Sort.size;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ms = await Store.i.list();
    final tr = await Store.i.list(trash: true);
    _total.clear();
    _audio.clear();
    for (final m in [...ms, ...tr]) {
      _total[m.id] = Store.i.totalBytes(m);
      _audio[m.id] = Store.i.audioBytes(m);
    }
    _sel.removeWhere((id) => !ms.any((m) => m.id == id));
    if (!mounted) return;
    setState(() {
      _meetings = ms;
      _trash = tr;
      _loading = false;
      _applySort();
    });
  }

  void _applySort() {
    if (_sort == _Sort.size) {
      _meetings.sort((a, b) => (_total[b.id] ?? 0).compareTo(_total[a.id] ?? 0));
    } else {
      _meetings.sort((a, b) => a.created.compareTo(b.created));
    }
  }

  List<Meeting> get _picked => [for (final m in _meetings) if (_sel.contains(m.id)) m];

  String _title(Meeting m) => m.name.isEmpty ? Store.folderName(m) : m.name;

  /// Shows exactly what will go and how big it is; returns the user's answer.
  Future<bool> _confirm({
    required String title,
    required String note,
    required List<String> files,
    required int bytes,
    required String yes,
  }) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$note\n'
                '${t('storage.total', {'size': sizeLabel(bytes), 'n': files.length})}',
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in files)
                      Text(f, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('storage.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  List<String> _filesOf(Meeting m, {bool audioOnly = false}) {
    final dir = Directory(audioOnly ? '${m.folder}/audio' : m.folder);
    if (!dir.existsSync()) return [];
    final base = Directory(m.folder).parent.path;
    return [
      for (final f in dir.listSync(recursive: true).whereType<File>())
        f.path.substring(base.length + 1),
    ]..sort();
  }

  Future<void> _deleteAudio() async {
    final ms = _picked.where((m) => (_audio[m.id] ?? 0) > 0).toList();
    if (ms.isEmpty) return;
    final noText = ms.where((m) => m.firstLine.isEmpty).length;
    final ok = await _confirm(
      title: t('storage.delete_audio_title'),
      note: [
        t('storage.delete_audio_note', {'n': ms.length}),
        if (noText > 0) t('storage.no_text_note', {'n': noText}),
      ].join('\n'),
      files: [for (final m in ms) ..._filesOf(m, audioOnly: true)],
      bytes: ms.fold(0, (s, m) => s + (_audio[m.id] ?? 0)),
      yes: t('storage.delete_audio'),
    );
    if (!ok) return;
    for (final m in ms) {
      await Store.i.deleteAudio(m);
    }
    await _load();
  }

  Future<void> _toTrash() async {
    final ms = _picked;
    if (ms.isEmpty) return;
    final ok = await _confirm(
      title: t('storage.trash_title', {'n': ms.length}),
      note: t('storage.trash_note', {'days': Store.trashDays}),
      files: [for (final m in ms) ..._filesOf(m)],
      bytes: ms.fold(0, (s, m) => s + (_total[m.id] ?? 0)),
      yes: t('storage.to_trash'),
    );
    if (!ok) return;
    for (final m in ms) {
      await Store.i.moveToTrash(m);
    }
    _sel.clear();
    await _load();
  }

  Future<void> _deleteForever(Meeting m) async {
    final ok = await _confirm(
      title: t('storage.forever_title'),
      note: t('storage.forever_note', {'name': _title(m)}),
      files: _filesOf(m),
      bytes: _total[m.id] ?? 0,
      yes: t('storage.delete_forever'),
    );
    if (!ok) return;
    await Store.i.deleteForever(m);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final used = _total.values.fold<int>(0, (a, b) => a + b);
    final packs = allPacks.fold<int>(0, (s, p) => s + Packs.sizeOnDisk(p));
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('storage.title')),
          bottom: TabBar(tabs: [
            Tab(text: t('storage.meetings')),
            Tab(text: t('storage.trash_n', {'n': _trash.length})),
          ]),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(children: [_meetingsTab(used, packs), _trashTab()]),
        bottomNavigationBar: _sel.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _deleteAudio,
                          child: Text(t('storage.delete_audio')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _toTrash,
                          child: Text(t('storage.trash_n', {'n': _sel.length})),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _meetingsTab(int used, int packs) {
    return ListView(
      children: [
        ListTile(
          title: Text(t('storage.usage', {
            'meetings': sizeLabel(used),
            'packs': sizeLabel(packs),
          })),
          subtitle: Text(t('storage.never_auto')),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<_Sort>(
            segments: [
              ButtonSegment(value: _Sort.size, label: Text(t('storage.largest'))),
              ButtonSegment(value: _Sort.age, label: Text(t('storage.oldest'))),
            ],
            selected: {_sort},
            onSelectionChanged: (v) => setState(() {
              _sort = v.first;
              _applySort();
            }),
          ),
        ),
        for (final m in _meetings)
          CheckboxListTile(
            value: _sel.contains(m.id),
            onChanged: (v) => setState(() {
              if (v == true) {
                _sel.add(m.id);
              } else {
                _sel.remove(m.id);
              }
            }),
            title: Text(_title(m), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                sizeLabel(_total[m.id] ?? 0),
                t('storage.audio_size', {'size': sizeLabel(_audio[m.id] ?? 0)}),
                t('storage.date', {
                  'd': m.created.day,
                  'm': m.created.month,
                  'y': m.created.year,
                }),
                if (m.firstLine.isEmpty) t('storage.no_transcript'),
              ].join(' · '),
            ),
          ),
      ],
    );
  }

  Widget _trashTab() {
    if (_trash.isEmpty) {
      return Center(child: Text(t('storage.trash_empty')));
    }
    return ListView(
      children: [
        ListTile(
          subtitle: Text(t('storage.trash_auto', {'days': Store.trashDays})),
        ),
        for (final m in _trash)
          ListTile(
            title: Text(_title(m), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_trashNote(m)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: t('storage.restore'),
                  icon: const Icon(Icons.restore),
                  onPressed: () async {
                    await Store.i.restore(m);
                    await _load();
                  },
                ),
                IconButton(
                  tooltip: t('storage.delete_forever'),
                  icon: const Icon(Icons.delete_forever),
                  onPressed: () => _deleteForever(m),
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _trashNote(Meeting m) {
    final at = Store.i.trashedAt(m);
    final size = sizeLabel(_total[m.id] ?? 0);
    final left = Store.trashDays - DateTime.now().difference(at).inDays;
    return t('storage.days_left', {'size': size, 'n': left.clamp(0, Store.trashDays)});
  }
}
