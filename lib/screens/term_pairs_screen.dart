import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../languages.dart';
import '../platform.dart';
import '../projects.dart';
import '../services/doc_text.dart';
import '../services/term_pairs.dart';
import '../settings.dart';
import 'widgets.dart';

/// The glossary: terms with a fixed translation, for one project or for
/// every meeting.
class TermPairsScreen extends StatefulWidget {
  const TermPairsScreen({super.key, this.project});
  final String? project;

  @override
  State<TermPairsScreen> createState() => _TermPairsScreenState();
}

class _TermPairsScreenState extends State<TermPairsScreen> {
  final _store = ProjectStore.instance;

  /// Whose terms are shown; null: the shared ones.
  late String? _project = _store.tree.get(widget.project)?.id;

  /// Projects offered: the one opened from, and those that have terms.
  List<String> get _projects => [
    for (final id in {
      ?_store.tree.get(widget.project)?.id,
      for (final p in savedPairs()) ?p.project,
    })
      if (_store.tree.get(id) != null) id,
  ];

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit([TermPair? old]) async {
    final p = await showModalBottomSheet<TermPair>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _PairEditor(old: old, project: _project),
    );
    if (p == null) return;
    await putPair(p, instead: old);
  }

  Future<void> _delete(TermPair p) async {
    final before = savedPairs();
    await savePairs([
      for (final x in before)
        if (!_same(x, p)) x,
    ]);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${t('delete')}: ${p.words.values.first}'),
          persist: false,
          action: SnackBarAction(
            label: t('undo'),
            onPressed: () => savePairs(before),
          ),
        ),
      );
  }

  static bool _same(TermPair a, TermPair b) =>
      a.project == b.project && mapEquals(a.words, b.words);

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv', 'tsv', 'txt'],
    );
    final path = files.isEmpty ? null : files.first.path;
    if (path == null) return;
    PairTable table;
    try {
      final name = files.first.name;
      final text = docBytesText(
        await File(path).readAsBytes(),
        name.substring(name.lastIndexOf('.') + 1).toLowerCase(),
      );
      table = readPairTable(text, project: _project);
    } catch (e) {
      debugPrint('glossary file unreadable: $e');
      table = const PairTable([], []);
    } finally {
      if (isAndroid) {
        try {
          await FilePicker.clearTemporaryFiles();
        } catch (_) {}
      }
    }
    if (!mounted) return;
    if (table.pairs.isEmpty) return _toast(t('term_none_found'));
    final add = await Navigator.of(context).push<List<TermPair>>(
      MaterialPageRoute(builder: (_) => TermImportScreen(table: table)),
    );
    if (add == null || add.isEmpty) return;
    await savePairs([...savedPairs(), ...add]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('term_pairs'))),
    body: Readable(
      child: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([Settings.instance, _store]),
          builder: (context, _) {
            final pairs = [
              for (final p in savedPairs().reversed)
                if (p.project == _project) p,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_projects.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final id in _projects) _scope(id),
                        _scope(null),
                      ],
                    ),
                  ),
                Expanded(
                  child: pairs.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              t('term_empty'),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: pairs.length,
                          itemBuilder: (_, i) => PairTile(
                            pairs[i],
                            onTap: () => _edit(pairs[i]),
                            trailing: IconButton(
                              tooltip: t('delete'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(pairs[i]),
                            ),
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('term_import'),
                          onPressed: _import,
                          child: Text(t('term_import')),
                        ),
                      ),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('term_add'),
                          onPressed: _edit,
                          child: Text(t('term_add')),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _scope(String? id) => ChoiceChip(
    label: Text(id == null ? t('term_shared') : _store.tree.get(id)!.name),
    selected: _project == id,
    onSelected: (_) => setState(() => _project = id),
  );
}

/// Saves [p] over [instead], or over the pair for the same term.
Future<void> putPair(TermPair p, {TermPair? instead}) => savePairs([
  for (final x in savedPairs())
    if (!(instead != null && _TermPairsScreenState._same(x, instead)) &&
        !x.sameTerm(p))
      x,
  p,
]);

/// One term: the first language, the others below it, and the note.
class PairTile extends StatelessWidget {
  const PairTile(
    this.pair, {
    super.key,
    this.onTap,
    this.trailing,
    this.leading,
    this.note,
  });
  final TermPair pair;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Widget? leading;

  /// Shown instead of the pair's own note.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final words = pair.words.values.toList();
    final below = note ?? pair.note;
    return ListTile(
      onTap: onTap,
      leading: leading,
      trailing: trailing,
      title: Text(words.first),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final w in words.skip(1))
            Text(w, style: text.bodyLarge?.copyWith(color: scheme.primary)),
          if (below.isNotEmpty) Text(below, style: text.bodySmall),
        ],
      ),
    );
  }
}

/// What a file holds, to tick before it is added. Terms already there are
/// not ticked and stay as they are.
class TermImportScreen extends StatefulWidget {
  const TermImportScreen({super.key, required this.table});
  final PairTable table;

  @override
  State<TermImportScreen> createState() => _TermImportScreenState();
}

class _TermImportScreenState extends State<TermImportScreen> {
  late final _known = savedPairs();
  late final _exists = {
    for (final p in widget.table.pairs)
      if (_known.any(p.sameTerm)) p,
  };
  late final _picked = {
    for (final p in widget.table.pairs)
      if (!_exists.contains(p)) p,
  };

  @override
  Widget build(BuildContext context) {
    final pairs = widget.table.pairs;
    final columns = [
      for (final c in widget.table.columns)
        if (c != null)
          c == 'note' ? t('term_note') : languageOf(c)?.native ?? c,
    ].join(', ');
    return Scaffold(
      appBar: AppBar(title: Text(t('term_import'))),
      body: Readable(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  t('term_found')
                      .replaceAll('{n}', '${pairs.length}')
                      .replaceAll('{x}', columns),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: pairs.length,
                  itemBuilder: (_, i) {
                    final p = pairs[i];
                    final there = _exists.contains(p);
                    void toggle() => setState(
                      () => _picked.contains(p)
                          ? _picked.remove(p)
                          : _picked.add(p),
                    );
                    return PairTile(
                      p,
                      note: there ? t('term_exists') : null,
                      leading: Checkbox(
                        value: _picked.contains(p),
                        onChanged: there ? null : (_) => toggle(),
                      ),
                      onTap: there ? null : toggle,
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  key: const ValueKey('term_import_add'),
                  onPressed: _picked.isEmpty
                      ? null
                      : () => Navigator.pop(context, _picked.toList()),
                  child: Text(
                    t('term_import_add').replaceAll('{n}', '${_picked.length}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Adds or changes one term, typed in two languages. A pair with more
/// languages keeps the others.
class _PairEditor extends StatefulWidget {
  const _PairEditor({this.old, this.project});
  final TermPair? old;
  final String? project;

  @override
  State<_PairEditor> createState() => _PairEditorState();
}

class _PairEditorState extends State<_PairEditor> {
  late final List<String> _langs = () {
    final have = widget.old?.words.keys.toList() ?? const <String>[];
    return {
      ...have,
      ...mixParts(Settings.instance.mixLang),
      'vi',
      'en',
    }.take(2).toList();
  }();
  late final _words = [
    for (final l in _langs) TextEditingController(text: widget.old?[l]),
  ];
  late final _note = TextEditingController(text: widget.old?.note);

  @override
  void dispose() {
    for (final c in [..._words, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready => _words.every((c) => c.text.trim().isNotEmpty);

  void _save() => Navigator.pop(
    context,
    TermPair(
      words: {
        ...?widget.old?.words,
        for (var i = 0; i < 2; i++) _langs[i]: _words[i].text.trim(),
      },
      note: _note.text.trim(),
      project: widget.old == null ? widget.project : widget.old!.project,
    ),
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          t(widget.old == null ? 'term_add' : 'term_edit'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (var i = 0; i < 2; i++)
          TextField(
            key: ValueKey('term_word_$i'),
            controller: _words[i],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: languageOf(_langs[i])?.native ?? _langs[i],
              suffixIcon: PopupMenuButton<String>(
                tooltip: t('translate_to'),
                icon: const Icon(Icons.language),
                onSelected: (v) => setState(() => _langs[i] = v),
                itemBuilder: (_) => [
                  for (final l in meetingLanguages)
                    if (l.code != _langs[1 - i])
                      PopupMenuItem(value: l.code, child: Text(l.native)),
                ],
              ),
            ),
          ),
        TextField(
          controller: _note,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: t('term_note'),
          ),
        ),
        FilledButton(
          key: const ValueKey('term_save'),
          onPressed: _ready ? _save : null,
          child: Text(t('save')),
        ),
      ],
    ),
  );
}

/// The words of [text] that can be tapped. Text written without spaces is
/// cut where its script changes, which mostly falls between words.
List<String> tapWords(String text) => [
  for (final m in RegExp(
    r"\p{Script=Han}+|\p{Script=Katakana}[\p{Script=Katakana}ー]*|"
    r"\p{Script=Hiragana}+|\p{Script=Thai}+|"
    r"(?:(?![\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}])"
    r"[\p{L}\p{M}\p{N}'’\-])+",
    unicode: true,
  ).allMatches(text))
    m[0]!,
];

/// Fixes how a term of [text] is translated, while the meeting goes on:
/// the words are tapped, not typed. [suggest] translates them. The pair is
/// saved for [project] and returned.
Future<TermPair?> fixTerm(
  BuildContext context, {
  required String text,
  required String from,
  required String to,
  required Future<String> Function(String words) suggest,
  String? project,
}) async {
  final p = await showModalBottomSheet<TermPair>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _TermFix(
      text: text,
      from: from,
      to: to,
      suggest: suggest,
      project: project,
    ),
  );
  if (p != null) await putPair(p);
  return p;
}

class _TermFix extends StatefulWidget {
  const _TermFix({
    required this.text,
    required this.from,
    required this.to,
    required this.suggest,
    this.project,
  });
  final String text;
  final String from;
  final String to;
  final Future<String> Function(String) suggest;
  final String? project;

  @override
  State<_TermFix> createState() => _TermFixState();
}

class _TermFixState extends State<_TermFix> {
  late final _parts = tapWords(widget.text);

  /// First and last word picked.
  int? _a, _b;
  final _as = TextEditingController();
  bool _typed = false;

  @override
  void dispose() {
    _as.dispose();
    super.dispose();
  }

  /// The picked words as they stand in the sentence.
  String get _term {
    if (_a == null) return '';
    var at = 0;
    var from = 0;
    for (var i = 0; i <= _b!; i++) {
      final p = widget.text.indexOf(_parts[i], at);
      if (i == _a) from = p;
      at = p + _parts[i].length;
    }
    return widget.text.substring(from, at);
  }

  /// A tap next to what is picked adds the word, on its edge takes it away,
  /// anywhere else starts over.
  void _tap(int i) {
    setState(() {
      if (_a == null || i < _a! - 1 || i > _b! + 1) {
        _a = _b = i;
      } else if (i == _a! - 1) {
        _a = i;
      } else if (i == _b! + 1) {
        _b = i;
      } else if (_a == _b) {
        _a = _b = null;
      } else if (i == _a) {
        _a = i + 1;
      } else {
        _b = i == _b ? i - 1 : i;
      }
    });
    final term = _term;
    if (_typed || term.isEmpty) return;
    widget.suggest(term).then((s) {
      if (mounted && !_typed && term == _term) {
        setState(() => _as.text = s);
      }
    }, onError: (Object e) => debugPrint('no suggestion: $e'));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final project = ProjectStore.instance.tree.get(widget.project);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(t('term_fix'), style: text.titleLarge),
          Text(t('term_fix_pick'), style: text.bodyMedium),
          Wrap(
            spacing: 6,
            children: [
              for (var i = 0; i < _parts.length; i++)
                FilterChip(
                  showCheckmark: false,
                  label: Text(_parts[i]),
                  selected: _a != null && i >= _a! && i <= _b!,
                  onSelected: (_) => _tap(i),
                ),
            ],
          ),
          TextField(
            key: const ValueKey('term_fix_as'),
            controller: _as,
            onChanged: (_) => setState(() => _typed = true),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: languageOf(widget.to)?.native ?? widget.to,
            ),
          ),
          Text(
            t('term_for').replaceAll('{x}', project?.name ?? t('term_shared')),
            style: text.bodySmall,
          ),
          FilledButton(
            key: const ValueKey('term_fix_save'),
            onPressed: _a == null || _as.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    TermPair(
                      words: {widget.from: _term, widget.to: _as.text.trim()},
                      project: project?.id,
                    ),
                  ),
            child: Text(t('term_fix_save')),
          ),
        ],
      ),
    );
  }
}
