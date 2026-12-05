import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/pipeline.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary_screen.dart';
import 'meeting_screen.dart';
import 'record_screen.dart';
import 'settings_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Meeting> _meetings = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Pipeline.instance.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    Pipeline.instance.removeListener(_reload);
    super.dispose();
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
      _meetings = list;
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
    final ext = src.path.contains('.') ? src.path.split('.').last : 'm4a';
    final m = Meeting(
      id: id,
      title: '# ${files.first.name}',
      createdAt: DateTime.now(),
      audioFile: 'audio.$ext',
    );
    await src.copy('${(await store.dirFor(id)).path}/${m.audioFile}');
    await store.save(m);
    if (Settings.instance.autoProcess) Pipeline.instance.process(id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('imported'))));
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('meetings')),
        actions: [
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
