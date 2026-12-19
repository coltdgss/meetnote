import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../projects.dart';
import '../services/docx.dart';
import '../services/llm.dart';
import '../services/memo.dart';
import '../services/usage.dart';
import '../settings.dart';
import '../storage.dart';
import 'widgets.dart';

String _s(Object? v) => v == null ? '' : '$v'.trim();
List<Map> _maps(Object? v) => [
  for (final x in (v is List ? v : const []))
    if (x is Map) x,
];

/// The meeting record in tables (see services/memo.dart): made on
/// request, then shown as sections of cards, with a Word file to send.
class MemoScreen extends StatefulWidget {
  const MemoScreen({super.key, required this.meeting});
  final Meeting meeting;

  @override
  State<MemoScreen> createState() => _MemoScreenState();
}

class _MemoScreenState extends State<MemoScreen> {
  Meeting get m => widget.meeting;
  Map<String, dynamic>? _memo;
  bool _busy = false;
  String? _error;

  /// Asking for a new memo (the form), even when one is saved.
  bool _redo = false;

  final _previous = TextEditingController();
  String? _previousName;
  ({Meeting meeting, String text})? _earlier;
  bool _useEarlier = true;

  @override
  void initState() {
    super.initState();
    _memo = memoOf(m);
    _findEarlier();
  }

  @override
  void dispose() {
    _previous.dispose();
    super.dispose();
  }

  Future<void> _findEarlier() async {
    try {
      await ProjectStore.instance.load();
      final all = await MeetingStore.instance.list();
      final e = previousMemo(m, all, ProjectStore.instance.tree);
      if (mounted) setState(() => _earlier = e);
    } catch (_) {}
  }

  String get _lang {
    final s = Settings.instance;
    return reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang);
  }

  Future<void> _pickFile() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['docx', 'txt', 'md'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    final f = File(picked.first.path!);
    final text = previousVersionText(await f.readAsBytes(), f.path);
    if (!mounted) return;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('memo_file_empty'))));
      return;
    }
    setState(() {
      _previous.text = text;
      _previousName = picked.first.name;
    });
  }

  Future<void> _make() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = Settings.instance;
      Usage.instance.check(
        free: s.isFree,
        newMeeting: false,
        requests: 1,
        providers: {s.effectiveLlm},
      );
      var previous = _previous.text.trim();
      if (previous.isEmpty && _useEarlier && _earlier != null) {
        previous = _earlier!.text;
      }
      final memo = await makeMemo(
        Analyzer.fromSettings(s),
        m,
        outputLang: _lang,
        chain: s.llmChain,
        previous: previous,
        glossary: s.glossary,
      );
      m.analysis = {...?m.analysis, 'memo': memo};
      await MeetingStore.instance.save(m);
      if (mounted) {
        setState(() {
          _memo = memo;
          _redo = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _markdown => memoMarkdown(_memo!, outputLang: _lang);

  String get _fileName {
    final n = _s(_memo?['title']).isNotEmpty
        ? _s(_memo!['title'])
        : displayTitle(m);
    final clean = n
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final short = clean.length > 60 ? clean.substring(0, 60).trim() : clean;
    return short.isEmpty ? 'MeetNote' : short;
  }

  Future<void> _shareDocx() async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$_fileName.docx');
    await f.writeAsBytes(
      markdownToDocx(_markdown, title: _s(_memo!['title']), compact: true),
      flush: true,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path)],
        subject: _s(_memo!['title']),
        text: _s(_memo!['conclusion']),
      ),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _markdown));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('memo_copied'))));
  }

  Future<void> _toggle(Map item) async {
    setState(() => item['done'] = item['done'] != true);
    m.analysis = {...?m.analysis, 'memo': _memo};
    await MeetingStore.instance.save(m);
  }

  @override
  Widget build(BuildContext context) {
    final showMemo = _memo != null && !_redo;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('memo')),
        actions: [
          if (showMemo) ...[
            IconButton(
              tooltip: t('share_docx'),
              icon: const Icon(Icons.description_outlined),
              onPressed: _shareDocx,
            ),
            IconButton(
              tooltip: t('memo_copy'),
              icon: const Icon(Icons.copy),
              onPressed: _copy,
            ),
            IconButton(
              tooltip: t('memo_redo'),
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _redo = true),
            ),
          ],
        ],
      ),
      body: SafeArea(child: showMemo ? _view(context) : _form(context)),
    );
  }

  Widget _form(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(t('memo_intro'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        if (m.analysisStale)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              t('stale_report'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Text(t('memo_previous'), style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(t('memo_previous_hint'), style: theme.textTheme.bodySmall),
        if (_earlier != null)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _useEarlier && _previous.text.trim().isEmpty,
            onChanged: _previous.text.trim().isEmpty
                ? (v) => setState(() => _useEarlier = v ?? false)
                : null,
            title: Text(t('memo_use_earlier')),
            subtitle: Text(
              '${displayTitle(_earlier!.meeting)} · '
              '${fmtDate(_earlier!.meeting.createdAt)}',
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pickFile,
          icon: const Icon(Icons.attach_file),
          label: Text(_previousName ?? t('memo_pick_file')),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _previous,
          minLines: 3,
          maxLines: 8,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: t('memo_paste'),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy || m.segments.isEmpty ? null : _make,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_awesome),
          label: Text(_busy ? t('memo_making') : t('memo_make')),
        ),
        if (_memo != null && !_busy)
          TextButton(
            onPressed: () => setState(() => _redo = false),
            child: Text(t('cancel')),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }

  Widget _view(BuildContext context) {
    final theme = Theme.of(context);
    final memo = _memo!;
    // Headings come from the Markdown, so screen and Word file match.
    final heads = [
      for (final l in _markdown.split('\n'))
        if (l.startsWith('## ')) l.substring(3),
    ];
    var h = 0;
    String next() => h < heads.length ? heads[h++] : '';

    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );

    Widget row(String head, List<(String, String)> lines) => Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (head.isNotEmpty)
              Text(
                head,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            for (final (label, text) in lines)
              if (text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$label: ',
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(text: text),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );

    final changes = _maps(memo['changes']);
    final parties = _maps(memo['parties']);
    final abilities = _maps(memo['abilities']);
    final rules = _maps(memo['rules']);
    final todo = _maps(memo['todo']);
    // Column names of each table, from its Markdown header row. Empty
    // sections have no table, so the tables are walked in order.
    var tableNo = 0;
    List<String> colsNext() {
      final lines = _markdown.split('\n');
      var seen = 0;
      for (var i = 0; i < lines.length - 1; i++) {
        if (lines[i].startsWith('|') && lines[i + 1].startsWith('|---')) {
          if (seen == tableNo) {
            tableNo++;
            return [
              for (final c in lines[i].split('|'))
                if (c.trim().isNotEmpty) c.trim(),
            ];
          }
          seen++;
        }
      }
      tableNo++;
      return const ['', '', '', '', ''];
    }

    final prio = {
      'high': theme.colorScheme.error,
      'medium': theme.colorScheme.tertiary,
      'low': theme.colorScheme.outline,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text(
          _s(memo['title']),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        if (m.analysisStale)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              t('stale_report'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        if (_s(memo['conclusion']).isNotEmpty)
          Card(
            color: theme.colorScheme.primaryContainer,
            margin: const EdgeInsets.only(top: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _s(memo['conclusion']),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
        if (changes.isNotEmpty)
          () {
            final c = colsNext();
            return section(next(), [
              for (final x in changes)
                row(_s(x['item']), [
                  (c.elementAtOrNull(1) ?? '', _s(x['before'])),
                  (c.elementAtOrNull(2) ?? '', _s(x['after'])),
                ]),
            ]);
          }(),
        if (parties.isNotEmpty)
          () {
            final c = colsNext();
            return section(next(), [
              for (final x in parties)
                row(_s(x['name']), [
                  (c.elementAtOrNull(0) ?? '', _s(x['group'])),
                  (c.elementAtOrNull(2) ?? '', _s(x['role'])),
                ]),
            ]);
          }(),
        if (abilities.isNotEmpty)
          () {
            final c = colsNext();
            return section(next(), [
              for (final x in abilities)
                row(_s(x['party']), [
                  (c.elementAtOrNull(1) ?? '', _s(x['can'])),
                  (c.elementAtOrNull(2) ?? '', _s(x['cannot'])),
                ]),
            ]);
          }(),
        if (rules.isNotEmpty)
          section(next(), [
            for (final r in rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: '• '),
                      if (_s(r['topic']).isNotEmpty)
                        TextSpan(
                          text: '${_s(r['topic'])}: ',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      TextSpan(text: _s(r['text'])),
                    ],
                  ),
                ),
              ),
          ]),
        if (todo.isNotEmpty)
          () {
            final c = colsNext();
            return section(next(), [
              for (final x in todo)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: CheckboxListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: x['done'] == true,
                    onChanged: (_) => _toggle(x),
                    title: Text(
                      _s(x['task']),
                      style: x['done'] == true
                          ? const TextStyle(
                              decoration: TextDecoration.lineThrough,
                            )
                          : null,
                    ),
                    subtitle: Text(
                      [
                        if (_s(x['owner']).isNotEmpty)
                          '${c.elementAtOrNull(3) ?? ''}: ${_s(x['owner'])}',
                        if (_s(x['due']).isNotEmpty)
                          '${c.elementAtOrNull(4) ?? ''}: ${_s(x['due'])}',
                      ].join(' · '),
                    ),
                    secondary: Icon(
                      Icons.flag,
                      color: prio[_s(x['priority'])] ?? prio['medium'],
                    ),
                  ),
                ),
            ]);
          }(),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _shareDocx,
          icon: const Icon(Icons.description_outlined),
          label: Text(t('share_docx')),
        ),
      ],
    );
  }
}
