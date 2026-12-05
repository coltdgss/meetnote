import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/pipeline.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary_screen.dart';
import 'meeting_screen.dart';
import 'people_screen.dart';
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
    final ext = audioExtension(files.first.name);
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
        title: const BrandTitle(),
        actions: [
          IconButton(
            tooltip: t('people'),
            icon: const Icon(Icons.groups_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const PeopleScreen())),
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
            ? _EmptyHome()
            : RefreshIndicator(
                onRefresh: _reload,
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    4,
                    12,
                    MediaQuery.paddingOf(context).bottom + 96,
                  ),
                  itemCount: _meetings.length + 1,
                  itemBuilder: (_, i) {
                    if (i == _meetings.length) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Center(child: Watermark()),
                      );
                    }
                    return _MeetingCard(
                      meeting: _meetings[i],
                      onTap: () => _open(_meetings[i]),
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

/// One meeting in the list: title, date, length and who spoke.
class _MeetingCard extends StatelessWidget {
  const _MeetingCard({required this.meeting, required this.onTap});
  final Meeting meeting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = meeting;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final speakers = meetingSpeakers(m);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle(m),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.schedule, size: 14, color: muted?.color),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${fmtDate(m.createdAt)} · ${fmtTime(m.durationSec)}',
                            style: muted,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (speakers.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          _AvatarStack(speakers),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(meeting: m),
            ],
          ),
        ),
      ),
    );
  }
}

/// Overlapping speaker avatars, at most four, then "+N".
class _AvatarStack extends StatelessWidget {
  const _AvatarStack(this.speakers);
  final List<SpeakerInfo> speakers;

  @override
  Widget build(BuildContext context) {
    const size = 20.0, step = 14.0;
    final shown = speakers.take(4).toList();
    final extra = speakers.length - shown.length;
    final bg = Theme.of(context).colorScheme.surfaceContainerLow;
    return SizedBox(
      height: size,
      width: step * (shown.length - 1) + size + (extra > 0 ? 24 : 0),
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: bg, width: 1.5),
                ),
                child: SpeakerAvatar(shown[i], size: size - 3),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: step * (shown.length - 1) + size + 4,
              top: 3,
              child: Text(
                '+$extra',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(size: 88),
          const SizedBox(height: 20),
          Text(t('no_meetings'), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          const Watermark(),
        ],
      ),
    ),
  );
}
