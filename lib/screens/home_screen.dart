import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../projects.dart';
import '../search.dart';
import '../services/pipeline.dart';
import '../services/sync.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary_screen.dart';
import 'meeting_screen.dart';
import 'projects_ui.dart';
import 'record_screen.dart';
import 'settings_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Meetings shown: the chosen project and search applied to [_all].
  List<Meeting> _meetings = [];
  List<Meeting> _all = [];
  bool _loading = true;
  bool _searching = false;
  final _search = TextEditingController();
  bool _wasSyncing = false;
  final _scaffold = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    Pipeline.instance.addListener(_reload);
    ProjectStore.instance.addListener(_applyFilter);
    SyncService.instance.addListener(_onSync);
    ProjectStore.instance.load();
    _reload();
    // Picks up what another phone added, and backs up this one.
    SyncService.instance.autoSync();
  }

  @override
  void dispose() {
    Pipeline.instance.removeListener(_reload);
    ProjectStore.instance.removeListener(_applyFilter);
    SyncService.instance.removeListener(_onSync);
    _search.dispose();
    super.dispose();
  }

  void _onSync() {
    final running = SyncService.instance.running;
    if (_wasSyncing && !running) _reload();
    _wasSyncing = running;
  }

  List<Meeting> _filtered(List<Meeting> all) {
    final store = ProjectStore.instance;
    return [
      for (final m in all)
        if (store.shows(m.id) && meetingMatches(m, _search.text)) m,
    ];
  }

  void _applyFilter() {
    if (mounted) setState(() => _meetings = _filtered(_all));
  }

  /// Which project is shown, and the search box, under the app bar.
  PreferredSizeWidget? _filterBar() {
    final store = ProjectStore.instance;
    final label = store.unfiledOnly
        ? t('project_none')
        : store.tree.pathLabel(store.current);
    if (label.isEmpty && !_searching) return null;
    final empty = !_loading && _meetings.isEmpty && _all.isNotEmpty;
    return PreferredSize(
      preferredSize: Size.fromHeight(
        (label.isEmpty ? 0 : 40) + (_searching ? 56 : 0) + (empty ? 28 : 0),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_searching)
              SizedBox(
                height: 52,
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: t('search_hint'),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        setState(() => _searching = false);
                        _applyFilter();
                      },
                    ),
                  ),
                  onChanged: (_) => _applyFilter(),
                ),
              ),
            if (label.isNotEmpty)
              SizedBox(
                height: 40,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    avatar: Icon(
                      store.unfiledOnly ? Icons.inbox_outlined : Icons.folder,
                      size: 18,
                    ),
                    label: Text(label, overflow: TextOverflow.ellipsis),
                    onPressed: () => _scaffold.currentState?.openDrawer(),
                    onDeleted: () => store.select(null),
                  ),
                ),
              ),
            if (empty)
              SizedBox(
                height: 28,
                child: Text(
                  t('no_results'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _reload() async {
    final list = await MeetingStore.instance.list();
    // A meeting still marked "recording" that is not being recorded now was
    // cut off (app killed or phone restarted): keep what was saved.
    for (final m in list) {
      if (m.status == MeetingStatus.recording &&
          m.id != RecordScreen.activeId) {
        m.status = MeetingStatus.recorded;
        m.error = 'interrupted';
        await MeetingStore.instance.save(m);
      }
    }
    if (!mounted) return;
    setState(() {
      _all = list;
      _meetings = _filtered(list);
      _loading = false;
    });
  }

  Future<void> _open(Meeting m) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MeetingScreen(meetingId: m.id)));
    _reload();
  }

  Future<void> _record() async {
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const RecordScreen()));
    await _reload();
    if (id != null && mounted) {
      final m = _meetings.where((x) => x.id == id).firstOrNull;
      if (m != null) _open(m);
    }
  }

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty || files.first.path == null) return;
    final src = File(files.first.path!);
    final store = MeetingStore.instance;
    final id = store.newId();
    final ext = audioExtension(files.first.name);
    final m = Meeting(
      id: id,
      title: '# ${files.first.name}',
      createdAt: DateTime.now(),
      audioFile: 'audio.$ext',
    );
    await src.copy('${(await store.dirFor(id)).path}/${m.audioFile}');
    await store.save(m);
    // Imported into the project being viewed.
    final project = ProjectStore.instance.current;
    if (project != null) await ProjectStore.instance.assign([id], project);
    if (Settings.instance.autoProcess) Pipeline.instance.process(id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('imported'))));
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffold,
      drawer: ProjectDrawer(meetingIds: [for (final m in _all) m.id]),
      appBar: AppBar(
        title: Text(t('meetings')),
        bottom: _filterBar(),
        actions: [
          IconButton(
            tooltip: t('search'),
            icon: const Icon(Icons.search),
            onPressed: () => setState(() => _searching = !_searching),
          ),
          IconButton(
            tooltip: t('dictionary'),
            icon: const Icon(Icons.translate),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const DictionaryScreen())),
          ),
          IconButton(
            tooltip: t('import_audio'),
            icon: const Icon(Icons.upload_file),
            onPressed: _import,
          ),
          IconButton(
            tooltip: t('settings'),
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
              setState(() {});
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _meetings.isEmpty
            ? Center(child: Text(t('no_meetings'), textAlign: TextAlign.center))
            : RefreshIndicator(
                onRefresh: _reload,
                child: ListView.separated(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + 96,
                  ),
                  itemCount: _meetings.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final m = _meetings[i];
                    return ListTile(
                      title: Text(
                        displayTitle(m),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${fmtDate(m.createdAt)} · ${fmtTime(m.durationSec)}',
                      ),
                      trailing: StatusChip(meeting: m),
                      onTap: () => _open(m),
                    );
                  },
                ),
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _record,
        icon: const Icon(Icons.mic),
        label: Text(t('record')),
      ),
    );
  }
}
