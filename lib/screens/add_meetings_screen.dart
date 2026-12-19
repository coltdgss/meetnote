import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../meeting_filter.dart';
import '../models.dart';
import '../projects.dart';
import '../search.dart';
import '../settings.dart';
import 'meeting_filter_bar.dart';
import 'widgets.dart';

/// Puts meetings into [project]: a list of every meeting not in it yet,
/// with search, to tick several at once. Returns how many were added.
Future<int> addMeetingsToProject(
  BuildContext context,
  Project project,
  List<Meeting> meetings,
) async {
  final ids = await Navigator.of(context).push<List<String>>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AddMeetingsScreen(project: project, meetings: meetings),
    ),
  );
  if (ids == null || ids.isEmpty) return 0;
  await ProjectStore.instance.assign(ids, project.id);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t('project_added')
              .replaceAll('{n}', '${ids.length}')
              .replaceAll('{p}', project.name),
        ),
      ),
    );
  }
  return ids.length;
}

class AddMeetingsScreen extends StatefulWidget {
  const AddMeetingsScreen({
    super.key,
    required this.project,
    required this.meetings,
  });
  final Project project;
  final List<Meeting> meetings;

  @override
  State<AddMeetingsScreen> createState() => _AddMeetingsScreenState();
}

class _AddMeetingsScreenState extends State<AddMeetingsScreen> {
  final _picked = <String>{};
  final _search = TextEditingController();
  final _filter = MeetingFilter();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tree = ProjectStore.instance.tree;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Meetings already in this project are not offered again.
    final candidates = [
      for (final m in widget.meetings)
        if (tree.projectOf(m.id) != widget.project.id) m,
    ];
    final shown = _filter.apply(
      [
        for (final m in candidates)
          if (meetingMatches(m, _search.text)) m,
      ],
      defaultLang: Settings.instance.meetingLang,
      projectOf: tree.projectOf,
      subtree: tree.subtree,
      projectOrder: tree.ordered(),
    );
    final allShown =
        shown.isNotEmpty && shown.every((m) => _picked.contains(m.id));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          t('project_add_title').replaceAll('{p}', widget.project.name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (shown.isNotEmpty)
            IconButton(
              key: const ValueKey('add_all'),
              tooltip: allShown ? t('pick_none') : t('pick_all'),
              icon: Icon(allShown ? Icons.deselect : Icons.select_all),
              onPressed: () => setState(() {
                for (final m in shown) {
                  allShown ? _picked.remove(m.id) : _picked.add(m.id);
                }
              }),
            ),
        ],
      ),
      body: Readable(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: t('search_hint'),
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: MeetingFilterBar(
                filter: _filter,
                meetings: candidates,
                showProject: true,
                sorts: const [
                  MeetingSort.newest,
                  MeetingSort.oldest,
                  MeetingSort.longest,
                  MeetingSort.title,
                  MeetingSort.project,
                ],
                onChanged: () => setState(() {}),
              ),
            ),
            if (candidates.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    shown.isEmpty
                        ? t('no_results')
                        : t('found_n').replaceAll('{n}', '${shown.length}') +
                              (_picked.isEmpty
                                  ? ''
                                  : ' · ${t('picked_n').replaceAll('{n}', '${_picked.length}')}'),
                    style: muted,
                  ),
                ),
              ),
            Expanded(
              child: candidates.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          t('project_add_none'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final m = shown[i];
                        final now = tree.projectOf(m.id);
                        return CheckboxListTile(
                          key: ValueKey('add_${m.id}'),
                          value: _picked.contains(m.id),
                          onChanged: (v) => setState(
                            () => v == true
                                ? _picked.add(m.id)
                                : _picked.remove(m.id),
                          ),
                          title: Text(
                            displayTitle(m),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // Where it is now: ticking it moves it here.
                          subtitle: Text(
                            '${fmtDate(m.createdAt)} · '
                            '${now == null ? t('project_none') : tree.pathLabel(now)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: _picked.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('add_done'),
              onPressed: () => Navigator.pop(context, _picked.toList()),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: Text(
                t('project_add_n').replaceAll('{n}', '${_picked.length}'),
              ),
            ),
    );
  }
}
