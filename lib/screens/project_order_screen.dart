import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../projects.dart';

/// Drag projects into the order they show in the drawer. Each level is
/// ordered on its own: projects move among their siblings.
class ProjectOrderScreen extends StatelessWidget {
  const ProjectOrderScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = ProjectStore.instance;
    return Scaffold(
      appBar: AppBar(title: Text(t('project_order'))),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final tree = store.tree;
          // Every level with something to order: the top, then each
          // project with two or more sub-projects.
          final parents = <String?>[
            null,
            ...tree.ordered(),
          ].where((p) => tree.children(p).length > 1).toList();
          if (parents.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  t('project_order_none'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  t('project_order_hint'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
              for (final parent in parents) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(
                    parent == null ? t('project_top') : tree.pathLabel(parent),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                _Level(parent: parent),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Level extends StatelessWidget {
  const _Level({required this.parent});
  final String? parent;

  @override
  Widget build(BuildContext context) {
    final store = ProjectStore.instance;
    final kids = store.tree.children(parent);
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) {
        final ids = [for (final p in kids) p.id];
        final id = ids.removeAt(from);
        ids.insert(to, id);
        store.reorder(parent, ids);
      },
      children: [
        for (var i = 0; i < kids.length; i++)
          ListTile(
            key: ValueKey('order_${kids[i].id}'),
            leading: const Icon(Icons.folder),
            title: Text(kids[i].name),
            trailing: ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_handle),
              ),
            ),
          ),
      ],
    );
  }
}
