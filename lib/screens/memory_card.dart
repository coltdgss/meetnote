import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/project_memory.dart';

/// At most this many people are offered before a recording.
const maxExpected = 10;

/// Who is ticked at first: those who usually come.
List<String> usualPeople(ProjectMemory m) => [
  for (final p in m.people.take(maxExpected))
    if (p.usual) p.name,
];

/// What the app remembers of the project, before recording: who usually
/// comes and what is still to do, each changed with one tap. Nothing has to
/// be touched: it is filled in already.
class MemoryCard extends StatefulWidget {
  const MemoryCard({
    super.key,
    required this.memory,
    required this.onPeople,
    required this.onDone,
    this.askPeople = true,
  });

  final ProjectMemory memory;

  /// False when the preparation already lists the people.
  final bool askPeople;
  final ValueChanged<List<String>> onPeople;
  final Future<void> Function(EarlierItem item, bool done) onDone;

  @override
  State<MemoryCard> createState() => _MemoryCardState();
}

class _MemoryCardState extends State<MemoryCard> {
  late final _coming = {...usualPeople(widget.memory)};
  final _done = <EarlierItem>{};
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final memory = widget.memory;
    final people = widget.askPeople
        ? memory.people.take(maxExpected).toList()
        : const <RememberedPerson>[];
    final todos = memory.openTodos;
    if (people.isEmpty && todos.isEmpty) return const SizedBox.shrink();
    return Card.outlined(
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t('memory_title'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (people.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(t('memory_people'), style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final p in people)
                    FilterChip(
                      label: Text(p.name),
                      selected: _coming.contains(p.name),
                      onSelected: (v) {
                        setState(
                          () =>
                              v ? _coming.add(p.name) : _coming.remove(p.name),
                        );
                        widget.onPeople([
                          for (final x in people)
                            if (_coming.contains(x.name)) x.name,
                        ]);
                      },
                    ),
                ],
              ),
            ],
            if (todos.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                t('memory_todos').replaceAll('{n}', '${todos.length}'),
                style: theme.textTheme.bodySmall,
              ),
              for (final x in _all ? todos : todos.take(3))
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _done.contains(x),
                  title: Text(
                    x.line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _done.contains(x)
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          )
                        : null,
                  ),
                  onChanged: (v) {
                    setState(() => v == true ? _done.add(x) : _done.remove(x));
                    widget.onDone(x, v == true);
                  },
                ),
              if (!_all && todos.length > 3)
                TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: Text(
                    t('memory_more').replaceAll('{n}', '${todos.length - 3}'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
