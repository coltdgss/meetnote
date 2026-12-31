import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../store.dart';
import '../transcriber.dart';
import '../words.dart';

/// The user's own words and fixes, for all meetings or one project, and
/// what each engine does with them.
class WordsScreen extends StatefulWidget {
  const WordsScreen({super.key, this.project = ''});
  final String project;
  @override
  State<WordsScreen> createState() => _WordsScreenState();
}

class _WordsScreenState extends State<WordsScreen> {
  late String _project = widget.project.trim();
  List<String> _projects = [];
  final _add = TextEditingController();

  WordList get _list => Words.of(_project);

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  Future<void> _loadProjects() async {
    final names = <String>{...Words.projects()};
    for (final m in await Store.i.list()) {
      if (m.project.trim().isNotEmpty) names.add(m.project.trim());
    }
    if (_project.isNotEmpty) names.add(_project);
    if (mounted) setState(() => _projects = names.toList()..sort());
  }

  Future<void> _save(WordList w) async {
    await Words.put(_project, w);
    if (mounted) setState(() {});
  }

  Future<void> _addWords() async {
    // Several at once, one per line or separated by commas.
    final items = _add.text
        .split(RegExp(r'[,\n;、，]'))
        .map((w) => w.trim())
        .where((w) => w.isNotEmpty);
    final w = _list;
    final have = {for (final x in w.words) x.toLowerCase()};
    final added = [for (final x in items) if (have.add(x.toLowerCase())) x];
    if (added.isEmpty) return;
    _add.clear();
    await _save(WordList(words: [...w.words, ...added], fixes: w.fixes));
  }

  Future<void> _editFix([int? i]) async {
    final w = _list;
    final from = TextEditingController(text: i == null ? '' : w.fixes[i].from);
    final to = TextEditingController(text: i == null ? '' : w.fixes[i].to);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('words.fix_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: from,
              autofocus: true,
              decoration: InputDecoration(labelText: t('words.fix_from')),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: to,
              decoration: InputDecoration(labelText: t('words.fix_to')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('common.save'))),
        ],
      ),
    );
    final f = from.text.trim();
    final r = to.text.trim();
    from.dispose();
    to.dispose();
    if (ok != true || f.isEmpty || f == r) return;
    final fixes = [...w.fixes];
    if (i == null) {
      fixes.add(WordFix(f, r));
    } else {
      fixes[i] = WordFix(f, r);
    }
    await _save(WordList(words: w.words, fixes: fixes));
  }

  @override
  Widget build(BuildContext context) {
    final w = _list;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('words.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(t('words.intro')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _project,
            decoration: InputDecoration(labelText: t('words.scope')),
            items: [
              DropdownMenuItem(value: '', child: Text(t('words.scope_all'))),
              for (final p in _projects)
                DropdownMenuItem(
                  value: p,
                  child: Text(t('words.scope_project', {'project': p})),
                ),
            ],
            onChanged: (v) => setState(() => _project = v ?? ''),
          ),
          if (_project.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(t('words.scope_project_hint'), style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 20),
          Text(t('words.words_header'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(t('words.words_hint'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _add,
                  decoration: InputDecoration(hintText: t('words.add_hint')),
                  onSubmitted: (_) => _addWords(),
                ),
              ),
              IconButton(
                tooltip: t('words.add'),
                icon: const Icon(Icons.add),
                onPressed: _addWords,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final word in w.words)
                InputChip(
                  label: Text(word),
                  onDeleted: () => _save(WordList(
                    words: [...w.words]..remove(word),
                    fixes: w.fixes,
                  )),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(t('words.fixes_header'), style: theme.textTheme.titleSmall),
              ),
              TextButton.icon(
                onPressed: () => _editFix(),
                icon: const Icon(Icons.add),
                label: Text(t('words.add_fix')),
              ),
            ],
          ),
          Text(t('words.fixes_hint'), style: theme.textTheme.bodySmall),
          for (final (i, f) in w.fixes.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${f.from}  →  ${f.to.isEmpty ? t('words.fix_delete') : f.to}'),
              onTap: () => _editFix(i),
              trailing: IconButton(
                tooltip: t('words.remove'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _save(WordList(
                  words: w.words,
                  fixes: [...w.fixes]..removeAt(i),
                )),
              ),
            ),
          const SizedBox(height: 24),
          Text(t('words.support_header'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final e in Engine.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('• ${engineLabel(e)}: ${wordSupport(e)}'),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('• ${t('words.support_fixes')}'),
          ),
        ],
      ),
    );
  }
}
