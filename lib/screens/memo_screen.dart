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
import '../services/translate.dart';
import '../services/usage.dart';
import '../settings.dart';
import '../storage.dart';
import 'widgets.dart';

String _s(Object? v) => v == null ? '' : '$v'.trim();

/// The meeting record in tables (see services/memo.dart): made on
/// request, then shown as sections of cards that can be edited, added to
/// and deleted before the Word file is sent. A point's line number opens
/// that line of the transcript ([openLine], 1-based).
class MemoScreen extends StatefulWidget {
  const MemoScreen({super.key, required this.meeting, this.openLine});
  final Meeting meeting;
  final Future<void> Function(Object? seg)? openLine;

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

  /// Language the memo is written in, chosen on the form before making
  /// it. Starts from the memo already saved, else the meeting's report
  /// language.
  late String _lang = _startLang();

  String _startLang() {
    final saved = _s(_memo?['lang']);
    if (_langOptions.containsKey(saved)) return saved;
    final s = Settings.instance;
    final l = reportLangFor(m.outputLang ?? s.outputLang, m.meetingLang);
    return _langOptions.containsKey(l) ? l : 'meeting';
  }

  /// Every written language, both (vi + ja), and "same as the meeting".
  Map<String, String> get _langOptions => {
    ...languageOptions,
    'meeting': t('lang_meeting'),
    'both': t('lang_both'),
  };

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
        outputLang: reportLangFor(_lang, m.meetingLang),
        chain: s.llmChain,
        previous: previous,
        glossary: s.contextText,
      );
      // Versions in other languages were of the old memo.
      m.analysis = {...?m.analysis, 'memo': memo}..remove('memo_by_lang');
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
    item['done'] = item['done'] != true;
    await _save();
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
              tooltip: t('memo_translate'),
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.translate),
              onPressed: _busy ? null : _translate,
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
      body: Readable(
        child: SafeArea(child: showMemo ? _view(context) : _form(context)),
      ),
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
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _lang,
          decoration: InputDecoration(
            labelText: t('memo_lang'),
            helperText: t('memo_lang_hint'),
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final e in _langOptions.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: _busy ? null : (v) => setState(() => _lang = v ?? _lang),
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

  /// Versions of the memo in other languages, by language code. Each is
  /// its own document: edits to one do not change the others.
  Map<String, dynamic> get _byLang {
    final v = m.analysis?['memo_by_lang'];
    return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  }

  /// Puts the memo into another language: a version made before is
  /// reopened, otherwise the memo is translated (one AI request, the
  /// meeting is not read again). The current version is kept.
  Future<void> _translate() async {
    final memo = _memo!;
    final from = memoLang(memo, _lang);
    final have = _byLang;
    final pick = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('memo_translate')),
        children: [
          for (final e in _langOptions.entries)
            if (e.key != from && e.key != 'meeting')
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, e.key),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    have.containsKey(e.key)
                        ? Icons.translate
                        : Icons.auto_awesome_outlined,
                  ),
                  title: Text(e.value),
                  subtitle: Text(
                    t(
                      have.containsKey(e.key)
                          ? 'out_lang_saved'
                          : 'out_lang_translate',
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Map<String, dynamic> next;
      if (have[pick] is Map) {
        next = Map<String, dynamic>.from(have[pick] as Map);
      } else {
        final s = Settings.instance;
        Usage.instance.check(
          free: s.isFree,
          newMeeting: false,
          requests: 1,
          providers: {s.effectiveLlm},
        );
        next = await translateMemo(Analyzer.fromSettings(s), memo, pick);
      }
      final all = {...have, from: memo};
      all.remove(pick);
      m.analysis = {...?m.analysis, 'memo': next, 'memo_by_lang': all};
      await MeetingStore.instance.save(m);
      if (mounted) {
        setState(() {
          _memo = next;
          _lang = pick;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${t('out_lang_failed')} ${friendlyError('$e')}'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() {});
    m.analysis = {...?m.analysis, 'memo': _memo};
    await MeetingStore.instance.save(m);
  }

  /// Edits one item of the list [list] (a new one when [index] is null),
  /// or deletes it. [fields] are (key, label, choices); choices are
  /// (value, label) pairs for a field picked from a list.
  Future<void> _editItem(
    String list,
    int? index,
    List<(String, String, List<(String, String)>?)> fields,
  ) async {
    final items = [
      for (final x in (_memo![list] is List ? _memo![list] as List : const []))
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    final item = index == null ? <String, dynamic>{} : items[index];
    final result = await _editDialog(
      title: index == null ? t('memo_add') : t('memo_edit'),
      fields: fields,
      values: item,
      canDelete: index != null,
    );
    if (result == null) return;
    if (result.isEmpty) {
      items.removeAt(index!);
    } else if (index == null) {
      items.add(result);
    } else {
      items[index] = {...item, ...result};
    }
    _memo![list] = items;
    await _save();
  }

  /// Edits plain fields of the memo itself, or of its 'info' block.
  Future<void> _editFields(
    List<(String, String, List<(String, String)>?)> fields, {
    bool info = false,
  }) async {
    final target = info
        ? Map<String, dynamic>.from((_memo!['info'] as Map?) ?? const {})
        : _memo!;
    final result = await _editDialog(
      title: t('memo_edit'),
      fields: fields,
      values: target,
      canDelete: false,
    );
    if (result == null) return;
    if (info) {
      _memo!['info'] = {...target, ...result};
    } else {
      _memo!.addAll(result);
    }
    await _save();
  }

  /// A dialog with one text field (or a choice) per field. Returns the new
  /// values, {} to delete, or null when cancelled.
  Future<Map<String, dynamic>?> _editDialog({
    required String title,
    required List<(String, String, List<(String, String)>?)> fields,
    required Map values,
    required bool canDelete,
  }) {
    final ctrl = {
      for (final (k, _, choices) in fields)
        if (choices == null) k: TextEditingController(text: _s(values[k])),
    };
    final picked = {
      for (final (k, _, choices) in fields)
        if (choices != null)
          k: choices.any((c) => c.$1 == _s(values[k]))
              ? _s(values[k])
              : choices.first.$1,
    };
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (k, label, choices) in fields)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: choices == null
                          ? TextField(
                              controller: ctrl[k],
                              minLines: 1,
                              maxLines: 6,
                              decoration: InputDecoration(
                                labelText: label,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            )
                          : DropdownButtonFormField<String>(
                              initialValue: picked[k],
                              decoration: InputDecoration(
                                labelText: label,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                for (final (v, l) in choices)
                                  DropdownMenuItem(value: v, child: Text(l)),
                              ],
                              onChanged: (v) => set(() => picked[k] = v!),
                            ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (canDelete)
              TextButton(
                onPressed: () => Navigator.pop(c, <String, dynamic>{}),
                child: Text(
                  t('delete'),
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, <String, dynamic>{
                for (final e in ctrl.entries) e.key: e.value.text.trim(),
                ...picked,
              }),
              child: Text(t('save')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _view(BuildContext context) {
    final theme = Theme.of(context);
    final memo = _memo!;
    final l = memoLabels(memoLang(memo, _lang));
    final titles = memoSections(memo, l);
    final info = memo['info'] is Map ? memo['info'] as Map : const {};
    final prioNames = l['prio']!.split('|');
    final prio = [
      ('high', prioNames[0]),
      ('medium', prioNames[1]),
      ('low', prioNames[2]),
    ];
    final prioColor = {
      'high': theme.colorScheme.error,
      'medium': theme.colorScheme.tertiary,
      'low': theme.colorScheme.outline,
    };
    List<String> cols(String k) => l['${k}_cols']!.split('|');

    // The line a point comes from, as a small chip that opens it.
    Widget? line(Object? seg) =>
        seg is num && seg > 0 && widget.openLine != null
        ? ActionChip(
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            label: Text('#${seg.toInt()}'),
            onPressed: () => widget.openLine!(seg),
          )
        : null;

    Widget section(String key, List<Widget> children, {VoidCallback? add}) {
      final title = titles[key];
      if (title == null && add == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title ?? l[key]!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (add != null)
                  IconButton(
                    tooltip: t('memo_add'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add),
                    onPressed: add,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      );
    }

    Widget card(
      String head,
      List<(String, String)> lines, {
      Object? seg,
      VoidCallback? onTap,
    }) {
      final chip = line(seg);
      return Card(
        margin: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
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
                                  if (label.isNotEmpty)
                                    TextSpan(
                                      text: '$label: ',
                                      style: TextStyle(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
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
                ?chip,
              ],
            ),
          ),
        ),
      );
    }

    List<Map> items(String k) => [
      for (final x in (memo[k] is List ? memo[k] as List : const []))
        if (x is Map) x,
    ];

    final decisions = items('decisions');
    final changes = items('changes');
    final parties = items('parties');
    final abilities = items('abilities');
    final rules = items('rules');
    final risks = items('risks');
    final todo = items('todo');

    final fDecision = [
      ('text', cols('decisions')[0], null),
      ('by', cols('decisions')[1], null),
    ];
    final fChange = [
      ('item', cols('changes')[0], null),
      ('before', cols('changes')[1], null),
      ('after', cols('changes')[2], null),
    ];
    final fParty = [
      ('group', cols('parties')[0], null),
      ('name', cols('parties')[1], null),
      ('role', cols('parties')[2], null),
    ];
    final fAbility = [
      ('party', cols('abilities')[0], null),
      ('can', cols('abilities')[1], null),
      ('cannot', cols('abilities')[2], null),
    ];
    final fRule = [('topic', '', null), ('text', l['rules']!, null)];
    final fRisk = <(String, String, List<(String, String)>?)>[
      ('kind', '', [('risk', l['risk']!), ('question', l['question']!)]),
      ('text', l['risks']!, null),
    ];
    final fTodo = <(String, String, List<(String, String)>?)>[
      ('task', cols('todo')[2], null),
      ('priority', cols('todo')[1], prio),
      ('owner', cols('todo')[3], null),
      ('due', cols('todo')[4], null),
    ];
    final fInfo = [
      for (final k in [
        'date',
        'place',
        'purpose',
        'attendees',
        'absent',
        'recorder',
      ])
        (k, l[k]!, null),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Text(t('memo_tap_edit'), style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        InkWell(
          onTap: () => _editFields([
            ('title', t('memo_title'), null),
            ('conclusion', l['conclusion']!, null),
            ('next_meeting', l['next_meeting']!, null),
          ]),
          child: Text(
            _s(memo['title']),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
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
        const SizedBox(height: 8),
        card(l['info']!, [
          for (final k in fInfo)
            if (_s(info[k.$1]).isNotEmpty) (k.$2, _s(info[k.$1])),
        ], onTap: () => _editFields(fInfo, info: true)),
        if (_s(memo['conclusion']).isNotEmpty)
          Card(
            color: theme.colorScheme.primaryContainer,
            margin: const EdgeInsets.only(top: 4),
            child: InkWell(
              onTap: () =>
                  _editFields([('conclusion', l['conclusion']!, null)]),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${l['conclusion']}: ${_s(memo['conclusion'])}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ),
        section('decisions', [
          for (final (i, x) in decisions.indexed)
            card(
              _s(x['text']),
              [(cols('decisions')[1], _s(x['by']))],
              seg: x['seg'],
              onTap: () => _editItem('decisions', i, fDecision),
            ),
        ], add: () => _editItem('decisions', null, fDecision)),
        section('changes', [
          for (final (i, x) in changes.indexed)
            card(
              _s(x['item']),
              [
                (cols('changes')[1], _s(x['before'])),
                (cols('changes')[2], _s(x['after'])),
              ],
              seg: x['seg'],
              onTap: () => _editItem('changes', i, fChange),
            ),
        ], add: () => _editItem('changes', null, fChange)),
        section('parties', [
          for (final (i, x) in parties.indexed)
            card(_s(x['name']), [
              (cols('parties')[0], _s(x['group'])),
              (cols('parties')[2], _s(x['role'])),
            ], onTap: () => _editItem('parties', i, fParty)),
        ], add: () => _editItem('parties', null, fParty)),
        section('abilities', [
          for (final (i, x) in abilities.indexed)
            card(_s(x['party']), [
              (cols('abilities')[1], _s(x['can'])),
              (cols('abilities')[2], _s(x['cannot'])),
            ], onTap: () => _editItem('abilities', i, fAbility)),
        ], add: () => _editItem('abilities', null, fAbility)),
        section('rules', [
          for (final (i, x) in rules.indexed)
            card(
              _s(x['topic']),
              [('', _s(x['text']))],
              seg: x['seg'],
              onTap: () => _editItem('rules', i, fRule),
            ),
        ], add: () => _editItem('rules', null, fRule)),
        section('risks', [
          for (final (i, x) in risks.indexed)
            card(
              l[_s(x['kind']) == 'question' ? 'question' : 'risk']!,
              [('', _s(x['text']))],
              seg: x['seg'],
              onTap: () => _editItem('risks', i, fRisk),
            ),
        ], add: () => _editItem('risks', null, fRisk)),
        section('todo', [
          for (final (i, x) in todo.indexed)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsets.only(left: 4, right: 8),
                onTap: () => _editItem('todo', i, fTodo),
                leading: Checkbox(
                  value: x['done'] == true,
                  onChanged: (_) => _toggle(x),
                ),
                title: Text(
                  _s(x['task']),
                  style: x['done'] == true
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
                subtitle: Text(
                  [
                    if (_s(x['owner']).isNotEmpty)
                      '${cols('todo')[3]}: ${_s(x['owner'])}',
                    if (_s(x['due']).isNotEmpty)
                      '${cols('todo')[4]}: ${_s(x['due'])}',
                  ].join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ?line(x['seg']),
                    Icon(
                      Icons.flag,
                      color:
                          prioColor[_s(x['priority'])] ?? prioColor['medium'],
                    ),
                  ],
                ),
              ),
            ),
        ], add: () => _editItem('todo', null, fTodo)),
        if (titles['next_meeting'] != null)
          section('next_meeting', [
            card(
              '',
              [('', _s(memo['next_meeting']))],
              onTap: () =>
                  _editFields([('next_meeting', l['next_meeting']!, null)]),
            ),
          ]),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            '${titles['signoff']} — ${t('memo_signoff_note')}',
            style: theme.textTheme.bodySmall,
          ),
        ),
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
