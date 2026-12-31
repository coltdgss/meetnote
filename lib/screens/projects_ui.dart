import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../projects.dart';
import '../services/term_pairs.dart';
import 'add_meetings_screen.dart';
import 'people_screen.dart';
import 'meeting_calendar_screen.dart';
import 'prep_list_screen.dart';
import 'schedule_screen.dart';
import 'project_order_screen.dart';
import 'sync_screen.dart';
import 'trash_screen.dart';
import 'widgets.dart';
import 'spotlight.dart';

/// Asks for a project name. Returns null when cancelled.
Future<String?> askProjectName(
  BuildContext context, {
  required String title,
  String initial = '',
}) async {
  final c = TextEditingController(text: initial);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: t('project_name')),
        onSubmitted: (_) => Navigator.pop(ctx, true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t('save')),
        ),
      ],
    ),
  );
  final name = c.text.trim();
  disposeAfterDialog(c);
  return ok == true && name.isNotEmpty ? name : null;
}

/// The project the user picked; [id] is null for "no project".
class ProjectChoice {
  const ProjectChoice(this.id);
  final String? id;
}

/// Lets the user pick a project from the tree, or make a new one.
/// [canPick] hides projects that cannot be chosen.
Future<ProjectChoice?> pickProject(
  BuildContext context, {
  required String title,
  String? selected,
  String noneLabel = '',
  bool Function(Project p)? canPick,
}) {
  final store = ProjectStore.instance;
  return showDialog<ProjectChoice>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final rows = <Widget>[];
        void add(String? parent, int level) {
          for (final p in store.tree.children(parent)) {
            final ok = canPick?.call(p) ?? true;
            rows.add(
              ListTile(
                dense: true,
                enabled: ok,
                contentPadding: EdgeInsets.only(left: 8.0 + 20 * level),
                leading: Icon(
                  p.id == selected
                      ? Icons.folder_special
                      : Icons.folder_outlined,
                ),
                title: Text(p.name),
                onTap: () => Navigator.pop(ctx, ProjectChoice(p.id)),
              ),
            );
            add(p.id, level + 1);
          }
        }

        add(null, 0);
        return AlertDialog(
          title: Text(title),
          contentPadding: const EdgeInsets.only(top: 12),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (noneLabel.isNotEmpty)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.inbox_outlined),
                    title: Text(noneLabel),
                    onTap: () => Navigator.pop(ctx, const ProjectChoice(null)),
                  ),
                ...rows,
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: Text(t('project_new')),
                  onTap: () async {
                    final name = await askProjectName(
                      ctx,
                      title: t('project_new'),
                    );
                    if (name == null) return;
                    await store.create(name);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('cancel')),
            ),
          ],
        );
      },
    ),
  );
}

/// Files meetings into a project the user picks. Returns true if moved.
Future<bool> moveMeetingsToProject(
  BuildContext context,
  List<String> meetingIds,
) async {
  final store = ProjectStore.instance;
  await store.load();
  if (!context.mounted) return false;
  final current = meetingIds.length == 1
      ? store.tree.projectOf(meetingIds.first)
      : null;
  final choice = await pickProject(
    context,
    title: t('move_to_project'),
    selected: current,
    noneLabel: t('project_none'),
  );
  if (choice == null) return false;
  await store.assign(meetingIds, choice.id);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          choice.id == null
              ? t('moved_out')
              : t('moved_to')
                    .replaceAll('{p}', store.tree.pathLabel(choice.id)),
        ),
      ),
    );
  }
  return true;
}

/// Width of [ProjectDrawer] when it is always shown.
const dockedDrawerWidth = 280.0;

/// Side menu of the home screen: all meetings, unfiled meetings and the
/// project tree, with its own add / rename / move / delete actions.
class ProjectDrawer extends StatefulWidget {
  const ProjectDrawer({
    super.key,
    required this.meetings,
    this.docked = false,
    this.onTrashChanged,
  });

  /// Called after the trash was open: meetings may be back in the list.
  final VoidCallback? onTrashChanged;

  /// Always shown beside the list (wide computer windows) instead of
  /// sliding over it.
  final bool docked;

  /// Every meeting: for the counts, and to add some to a project.
  final List<Meeting> meetings;

  List<String> get meetingIds => [for (final m in meetings) m.id];

  @override
  State<ProjectDrawer> createState() => _ProjectDrawerState();
}

class _ProjectDrawerState extends State<ProjectDrawer> {
  final _collapsed = <String>{};
  ProjectStore get _store => ProjectStore.instance;

  void _pick(String? id, {bool unfiled = false}) {
    _store.select(id, unfiled: unfiled);
    _close();
  }

  void _close() {
    if (!widget.docked) Navigator.of(context).pop();
  }

  Future<void> _addChild(String? parent) async {
    final name = await askProjectName(
      context,
      title: parent == null ? t('project_new') : t('project_new_sub'),
    );
    if (name == null) return;
    await _store.create(name, parentId: parent);
    if (parent != null) _collapsed.remove(parent);
  }

  Future<void> _menu(Project p, String action) async {
    switch (action) {
      case 'sub':
        await _addChild(p.id);
      case 'add':
        await addMeetingsToProject(context, p, widget.meetings);
      case 'rename':
        final name = await askProjectName(
          context,
          title: t('project_rename'),
          initial: p.name,
        );
        if (name != null) await _store.rename(p.id, name);
      case 'move':
        final tree = _store.tree;
        final choice = await pickProject(
          context,
          title: t('project_move'),
          selected: p.parentId,
          noneLabel: t('project_top'),
          canPick: (q) => tree.canMove(p.id, q.id, ProjectStore.maxDepth),
        );
        if (choice != null) await _store.moveProject(p.id, choice.id);
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(t('project_delete_q').replaceAll('{p}', p.name)),
            content: Text(t('project_delete_desc')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(t('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(t('delete')),
              ),
            ],
          ),
        );
        if (ok == true) {
          final parent = p.parentId;
          await _store.delete(p.id);
          await movePairs(p.id, parent);
        }
    }
  }

  List<Widget> _rows(String? parent, int level) {
    final scheme = Theme.of(context).colorScheme;
    final out = <Widget>[];
    for (final p in _store.tree.children(parent)) {
      final kids = _store.tree.children(p.id);
      final open = !_collapsed.contains(p.id);
      final selected = !_store.unfiledOnly && _store.current == p.id;
      out.add(
        ListTile(
          dense: true,
          selected: selected,
          selectedTileColor: scheme.secondaryContainer,
          contentPadding: EdgeInsets.only(left: 4.0 + 18 * level, right: 0),
          leading: SizedBox(
            width: 56,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 28,
                  child: kids.isEmpty
                      ? null
                      : IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            open ? Icons.expand_more : Icons.chevron_right,
                          ),
                          onPressed: () => setState(
                            () => open
                                ? _collapsed.add(p.id)
                                : _collapsed.remove(p.id),
                          ),
                        ),
                ),
                Icon(
                  open && kids.isNotEmpty ? Icons.folder_open : Icons.folder,
                ),
              ],
            ),
          ),
          title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${_store.count(p.id, widget.meetingIds)}'),
              PopupMenuButton<String>(
                onSelected: (v) => _menu(p, v),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'add',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.playlist_add),
                      title: Text(t('project_add')),
                    ),
                  ),
                  if (_store.tree.canAddChild(p.id, ProjectStore.maxDepth))
                    PopupMenuItem(
                      value: 'sub',
                      child: Text(t('project_new_sub')),
                    ),
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(t('project_rename')),
                  ),
                  PopupMenuItem(value: 'move', child: Text(t('project_move'))),
                  PopupMenuItem(value: 'delete', child: Text(t('delete'))),
                ],
              ),
            ],
          ),
          onTap: () => _pick(p.id),
        ),
      );
      if (open) out.addAll(_rows(p.id, level + 1));
    }
    return out;
  }

  void _openCalendar() {
    _close();
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const MeetingCalendarScreen()));
  }

  /// The other parts of the app, under the projects.
  List<Widget> _links() => [
    ListTile(
      leading: const Icon(Icons.groups_outlined),
      title: Text(t('people')),
      onTap: () {
        _close();
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const PeopleScreen()));
      },
    ),
    ListTile(
      leading: const Icon(Icons.fact_check_outlined),
      title: Text(t('prep_title')),
      onTap: () {
        _close();
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const PrepListScreen()));
      },
    ),
    Spotlight(
      id: 'calendar',
      text: t('spot_calendar'),
      radius: 8,
      onTap: _openCalendar,
      child: ListTile(
        key: const ValueKey('menu_calendar'),
        leading: const Icon(Icons.calendar_month_outlined),
        title: Text(t('cal_title')),
        onTap: _openCalendar,
      ),
    ),
    ListTile(
      key: const ValueKey('menu_schedule'),
      leading: const Icon(Icons.alarm_add),
      title: Text(t('cal_add')),
      onTap: () {
        _close();
        showScheduleMeeting(context);
      },
    ),
    ListTile(
      leading: const Icon(Icons.delete_outline),
      title: Text(t('trash')),
      onTap: () async {
        final changed = widget.onTrashChanged;
        final nav = Navigator.of(context);
        _close();
        await nav.push(MaterialPageRoute(builder: (_) => const TrashScreen()));
        changed?.call();
      },
    ),
    ListTile(
      leading: const Icon(Icons.backup_outlined),
      title: Text(t('drive_backup')),
      onTap: () {
        _close();
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SyncScreen()));
      },
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final unfiled = widget.meetingIds
        .where((m) => _store.tree.projectOf(m) == null)
        .length;
    return Drawer(
      width: widget.docked ? dockedDrawerWidth : null,
      shape: widget.docked ? const RoundedRectangleBorder() : null,
      elevation: widget.docked ? 0 : null,
      child: SafeArea(
        child: ListenableBuilder(
          listenable: _store,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) {
              // A phone on its side: the links scroll with the projects.
              final low = box.maxHeight < 600;
              return Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 12, 0, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  t('projects'),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              if (_store.tree.projects.values
                                      .where((p) => !p.deleted)
                                      .length >
                                  1)
                                IconButton(
                                  key: const ValueKey('project_order'),
                                  tooltip: t('project_order'),
                                  icon: const Icon(Icons.swap_vert),
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const ProjectOrderScreen(),
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: t('project_new'),
                                icon: const Icon(
                                  Icons.create_new_folder_outlined,
                                ),
                                onPressed: () => _addChild(null),
                              ),
                            ],
                          ),
                        ),
                        ListTile(
                          dense: true,
                          selected:
                              _store.current == null && !_store.unfiledOnly,
                          selectedTileColor: scheme.secondaryContainer,
                          leading: const Icon(Icons.all_inbox),
                          title: Text(t('all_meetings')),
                          trailing: Text('${widget.meetingIds.length}'),
                          onTap: () => _pick(null),
                        ),
                        ListTile(
                          dense: true,
                          selected: _store.unfiledOnly,
                          selectedTileColor: scheme.secondaryContainer,
                          leading: const Icon(Icons.inbox_outlined),
                          title: Text(t('project_none')),
                          trailing: Text('$unfiled'),
                          onTap: () => _pick(null, unfiled: true),
                        ),
                        const Divider(),
                        if (_store.tree.children(null).isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              t('projects_empty'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ..._rows(null, 0),
                        if (low) ...[const Divider(), ..._links()],
                      ],
                    ),
                  ),
                  if (!low) ...[const Divider(height: 1), ..._links()],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
