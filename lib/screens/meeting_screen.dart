import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/export.dart';
import '../services/learning.dart';
import '../services/pipeline.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary_screen.dart';
import 'projects_ui.dart';
import 'widgets.dart';

List _list(Object? v) => v is List ? v : const [];
String _s(Object? v) => v == null ? '' : '$v'.trim();

class MeetingScreen extends StatefulWidget {
  const MeetingScreen({super.key, required this.meetingId});
  final String meetingId;

  @override
  State<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends State<MeetingScreen> {
  Meeting? _m;
  final _player = AudioPlayer();
  bool _audioReady = false;

  @override
  void initState() {
    super.initState();
    Pipeline.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Pipeline.instance.removeListener(_load);
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final m = await MeetingStore.instance.load(widget.meetingId);
    if (!mounted || m == null) return;
    setState(() => _m = m);
    if (!_audioReady) {
      try {
        await _player.setFilePath(await MeetingStore.instance.audioPath(m));
        if (mounted) setState(() => _audioReady = true);
      } catch (_) {
        // Audio missing or unsupported: the report is still readable.
      }
    }
  }

  Future<void> _seek(Object? time) async {
    final sec = parseTime(time);
    if (sec == null || !_audioReady) return;
    await _player.seek(Duration(milliseconds: (sec * 1000).round()));
    _player.play();
  }

  Future<void> _rename() async {
    final m = _m!;
    final c = TextEditingController(text: displayTitle(m));
    final v = await _prompt(t('rename'), [c]);
    if (v != true || c.text.trim().isEmpty) return;
    m.title = c.text.trim();
    await MeetingStore.instance.save(m);
    _load();
  }

  /// Replacements the dictionary checks suggest for line [i].
  List<(String, String)> _suggestions(int i) => [
    for (final d in _m!.doubts)
      if (d.line == i && (d.kind == 'sound' || d.kind == 'latin'))
        (d.text, d.hint.split(' ').first),
  ];

  /// Marks a doubt as checked without changing the line.
  Future<void> _dismissDoubt(Doubt d) async {
    final m = _m!;
    m.doubts.remove(d);
    await MeetingStore.instance.save(m);
    if (mounted) setState(() {});
  }

  /// Lets the user fix a recognition error in one segment. The analysis is
  /// not rerun automatically, so several fixes can be made first.
  Future<void> _editSegment(int i) async {
    final m = _m!;
    final seg = m.segments[i];
    final c = TextEditingController(text: seg.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${t('edit_segment')} #${i + 1} · ${fmtTime(seg.start)}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(controller: c, autofocus: true, maxLines: null),
              // One-tap fixes suggested by the dictionary checks.
              if (_suggestions(i).isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (wrong, right) in _suggestions(i))
                      ActionChip(
                        avatar: const Icon(Icons.auto_fix_high, size: 16),
                        label: Text('$wrong → $right'),
                        onPressed: () =>
                            c.text = c.text.replaceAll(wrong, right),
                      ),
                  ],
                ),
              ],
              if (seg.original != null) ...[
                const SizedBox(height: 12),
                Text(
                  '${t('original_text')}: ${seg.original}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ],
          ),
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
    final text = c.text.trim();
    disposeAfterDialog(c);
    if (ok != true || text.isEmpty || text == seg.text) return;
    m.segments[i] = seg.withText(text);
    // The user checked this line.
    m.doubts.removeWhere((d) => d.line == i);
    // Learn the change so later meetings get it right by themselves, and fix
    // the same mistake elsewhere in this meeting.
    final s = Settings.instance;
    final fix = s.autoGlossary ? diffFix(seg.text, text) : null;
    var more = 0;
    if (fix != null) {
      await s.learnFix(fix.wrong, fix.right);
      final r = applyLearnedFixes(m.segments, {fix.wrong: fix.right});
      m.segments = r.segments;
      more = r.applied;
    }
    await MeetingStore.instance.save(m);
    if (!mounted) return;
    setState(() {});
    final msg = fix == null
        ? t('edited_reanalyze')
        : '${t('learned_fix')}: “${fix.wrong}” → “${fix.right}”. '
              '${more > 0 ? '${t('fixed_more').replaceAll('{n}', '$more')} ' : ''}'
              '${t('edited_reanalyze')}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(msg),
        action: fix == null
            ? null
            : SnackBarAction(
                label: t('forget'),
                onPressed: () => s.setLearnedFixes(
                  Map.of(s.learnedFixes)..remove(fix.wrong),
                ),
              ),
      ),
    );
  }

  /// Saves the user's feedback as a lesson for every later analysis.
  Future<void> _feedback([String? about]) async {
    final c = TextEditingController();
    const quick = [
      'fb_misread',
      'fb_not_fallacy',
      'fb_too_long',
      'fb_too_short',
      'fb_missed',
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('feedback')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (about != null)
                Text(
                  '“$about”',
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final k in quick)
                    ActionChip(
                      label: Text(t(k)),
                      onPressed: () => c.text = t(k),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: c,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: t('feedback_hint'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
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
    final note = c.text.trim();
    disposeAfterDialog(c);
    if (ok != true || note.isEmpty) return;
    await Settings.instance.addLesson(
      about == null ? note : 'About "$about": $note',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('feedback_saved'))));
  }

  Future<void> _renameSpeakers() async {
    final m = _m!;
    final labels = m.segments.map((s) => s.speaker).toSet().toList()..sort();
    final ctrls = {
      for (final l in labels)
        l: TextEditingController(
          text: m.speakerNames[l] ?? m.speakerGuesses[l] ?? '',
        ),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('rename_speakers')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t('speaker_names_hint'),
                style: Theme.of(c).textTheme.bodySmall,
              ),
              for (final l in labels)
                TextField(
                  controller: ctrls[l],
                  decoration: InputDecoration(
                    labelText: '${t('speaker')} $l',
                    helperText:
                        m.speakerNames[l] == null && m.speakerGuesses[l] != null
                        ? t('speaker_guess')
                        : null,
                  ),
                ),
              if (Settings.instance.knownPeople.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '${t('known_people')}: '
                  '${Settings.instance.knownPeople.take(12).join(', ')}',
                  style: Theme.of(c).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    m.speakerNames = {
      for (final e in ctrls.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    await MeetingStore.instance.save(m);
    if (Settings.instance.autoGlossary) {
      await Settings.instance.learnPeople(m.speakerNames.values);
    }
    _load();
  }

  Future<bool?> _prompt(String title, List<TextEditingController> ctrls) =>
      showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final x in ctrls) TextField(controller: x, autofocus: true),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('save')),
            ),
          ],
        ),
      );

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('delete_confirm')),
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
    if (ok != true) return;
    await _player.stop();
    await MeetingStore.instance.delete(widget.meetingId);
    if (mounted) Navigator.of(context).pop();
  }

  /// Lets the user pick quick / deep / expert for this run.
  Future<void> _chooseModeAndRun({required bool transcribe}) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('choose_mode')),
        children: [
          for (final k in const ['quick', 'deep', 'expert'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, k),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  k == Settings.instance.analysisMode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(t('mode_$k')),
                subtitle: Text(t('mode_${k}_desc')),
              ),
            ),
        ],
      ),
    );
    if (mode == null) return;
    Pipeline.instance.process(
      widget.meetingId,
      transcribe: transcribe,
      mode: mode,
    );
  }

  void _share() {
    final m = _m!;
    SharePlus.instance.share(
      ShareParams(text: meetingMarkdown(m), subject: displayTitle(m)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final running = Pipeline.instance.running[m.id];
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: GestureDetector(
            onTap: _rename,
            child: Text(
              displayTitle(m),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'share':
                    _share();
                  case 'speakers':
                    _renameSpeakers();
                  case 'reanalyze':
                    _chooseModeAndRun(transcribe: false);
                  case 'feedback':
                    _feedback();
                  case 'retranscribe':
                    Pipeline.instance.process(m.id);
                  case 'rename':
                    _rename();
                  case 'move':
                    moveMeetingsToProject(context, [m.id]);
                  case 'delete':
                    _delete();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'share', child: Text(t('share'))),
                PopupMenuItem(
                  value: 'speakers',
                  enabled: m.segments.isNotEmpty,
                  child: Text(t('rename_speakers')),
                ),
                PopupMenuItem(
                  value: 'reanalyze',
                  enabled: running == null && m.segments.isNotEmpty,
                  child: Text(t('reanalyze')),
                ),
                PopupMenuItem(
                  value: 'feedback',
                  enabled: m.analysis != null,
                  child: Text(t('feedback')),
                ),
                PopupMenuItem(
                  value: 'retranscribe',
                  enabled: running == null,
                  child: Text(t('retranscribe')),
                ),
                PopupMenuItem(value: 'rename', child: Text(t('rename'))),
                PopupMenuItem(value: 'move', child: Text(t('move_to_project'))),
                PopupMenuItem(value: 'delete', child: Text(t('delete'))),
              ],
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: t('tab_summary')),
              Tab(text: t('tab_logic')),
              Tab(text: t('tab_timeline')),
              Tab(text: t('tab_transcript')),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (_audioReady) _PlayerBar(player: _player),
              if (running != null)
                ListTile(
                  leading: const CircularProgressIndicator(),
                  title: Text(t('step_$running')),
                )
              else if (m.status == MeetingStatus.error)
                _ErrorBanner(
                  message: friendlyError(m.error),
                  onRetry: () => Pipeline.instance.process(
                    m.id,
                    transcribe: m.segments.isEmpty,
                  ),
                )
              else if (m.status == MeetingStatus.recorded)
                ListTile(
                  title: Text(
                    m.error != null
                        ? friendlyError(m.error)
                        : t('status_recorded'),
                  ),
                  trailing: FilledButton(
                    onPressed: () => _chooseModeAndRun(transcribe: true),
                    child: Text(t('process_now')),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: [
                    _SummaryTab(m: m, seek: _seek),
                    _LogicTab(m: m, seek: _seek, feedback: _feedback),
                    _TimelineTab(m: m, seek: _seek),
                    _TranscriptTab(
                      m: m,
                      seek: _seek,
                      edit: _editSegment,
                      dismiss: _dismissDoubt,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(Icons.error, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: SelectableText(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(t('retry'))),
        ],
      ),
    );
  }
}

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({required this.player});
  final AudioPlayer player;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            StreamBuilder<PlayerState>(
              stream: player.playerStateStream,
              builder: (_, snap) {
                final playing = snap.data?.playing ?? false;
                return IconButton(
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: playing ? player.pause : player.play,
                );
              },
            ),
            Expanded(
              child: StreamBuilder<Duration>(
                stream: player.positionStream,
                builder: (_, snap) {
                  final pos = snap.data ?? Duration.zero;
                  final total = player.duration ?? Duration.zero;
                  final max = total.inMilliseconds.toDouble();
                  return Row(
                    children: [
                      Expanded(
                        child: Slider(
                          value: max <= 0
                              ? 0
                              : pos.inMilliseconds
                                    .clamp(0, max.toInt())
                                    .toDouble(),
                          max: max <= 0 ? 1 : max,
                          onChanged: (v) =>
                              player.seek(Duration(milliseconds: v.round())),
                        ),
                      ),
                      Text(
                        '${fmtTime(pos.inSeconds)} / ${fmtTime(total.inSeconds)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _empty() => Padding(
  padding: const EdgeInsets.all(24),
  child: Center(child: Text(t('not_analyzed'))),
);

Widget _bullets(Iterable<String> items) {
  final l = items.where((x) => x.isNotEmpty).toList();
  if (l.isEmpty) return Text(t('none'));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final x in l) Bullet(x)],
  );
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.m, required this.seek});
  final Meeting m;
  final void Function(Object?) seek;

  @override
  Widget build(BuildContext context) {
    final a = m.analysis;
    if (a == null) return _empty();
    final actions = _list(a['action_items']);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (m.analysisMode != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: const Icon(Icons.psychology, size: 18),
              label: Text(
                '${t('analysis_mode')}: ${t('mode_${m.analysisMode}')}',
              ),
            ),
          ),
        SectionTitle(t('summary'), icon: Icons.notes),
        SelectableText(_s(a['summary'])),
        SectionTitle(t('key_points'), icon: Icons.star_outline),
        _bullets(_list(a['key_points']).map(_s)),
        SectionTitle(t('decisions'), icon: Icons.gavel),
        _bullets(_list(a['decisions']).map(_s)),
        SectionTitle(t('action_items'), icon: Icons.task_alt),
        if (actions.isEmpty) Text(t('none')),
        for (final e in actions)
          Card(
            child: ListTile(
              leading: const Icon(Icons.check_box_outline_blank),
              title: SelectableText(_s((e as Map)['task'])),
              subtitle: Text(
                [
                  if (_s(e['owner']).isNotEmpty)
                    '${t('owner')}: ${_s(e['owner'])}',
                  if (_s(e['due']).isNotEmpty) '${t('due')}: ${_s(e['due'])}',
                ].join(' · '),
              ),
            ),
          ),
        SectionTitle(t('recommendations'), icon: Icons.lightbulb_outline),
        _bullets(_list(a['recommendations']).map(_s)),
        if (m.terms.isNotEmpty) ...[
          SectionTitle(t('terms_in_meeting'), icon: Icons.menu_book),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final term in m.terms)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(term),
                  tooltip: t('dict_lookup'),
                  onPressed: () => showTermLookup(context, term),
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

class _LogicTab extends StatelessWidget {
  const _LogicTab({
    required this.m,
    required this.seek,
    required this.feedback,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(String) feedback;

  @override
  Widget build(BuildContext context) {
    final logic = m.analysis?['logic'];
    if (logic is! Map) return _empty();
    final scheme = Theme.of(context).colorScheme;
    final score = (num.tryParse(_s(logic['score'])) ?? 0).clamp(0, 10);
    Color verdictColor(String v) => switch (v) {
      'strong' => Colors.green,
      'weak' => Colors.orange,
      _ => scheme.error,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      t('logic_score'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    Text(
                      '$score/10',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: score / 10, minHeight: 8),
                const SizedBox(height: 12),
                SelectableText(_s(logic['overall'])),
                if (m.analysis?['verification'] is Map) ...[
                  const SizedBox(height: 8),
                  _VerificationLine(m.analysis!['verification'] as Map),
                ],
              ],
            ),
          ),
        ),
        SectionTitle(t('arguments'), icon: Icons.account_tree_outlined),
        if (_list(logic['arguments']).isEmpty) Text(t('none')),
        for (final e in _list(logic['arguments']))
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TimeChip(
                        _s((e as Map)['time']),
                        onTap: () => seek(e['time']),
                      ),
                      Expanded(
                        child: Text(
                          _s(e['speaker']),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(t('verdict_${_s(e['verdict'])}')),
                        side: BorderSide(color: verdictColor(_s(e['verdict']))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    _s(e['claim']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  _Quote(e),
                  if (_s(e['evidence']).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText('${t('evidence')}: ${_s(e['evidence'])}'),
                  ],
                  if (_s(e['comment']).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText(
                      _s(e['comment']),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: _FeedbackButton(() => feedback(_s(e['claim']))),
                  ),
                ],
              ),
            ),
          ),
        SectionTitle(t('contradictions'), icon: Icons.compare_arrows),
        if (_list(logic['contradictions']).isEmpty) Text(t('none')),
        for (final e in _list(logic['contradictions']))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: TimeChip(
              _s((e as Map)['time']),
              onTap: () => seek(e['time']),
            ),
            title: SelectableText(_s(e['description'])),
            subtitle: _Quote(e),
            trailing: _FeedbackButton(() => feedback(_s(e['description']))),
          ),
        SectionTitle(t('fallacies'), icon: Icons.report_gmailerrorred),
        if (_list(logic['fallacies']).isEmpty) Text(t('none')),
        for (final e in _list(logic['fallacies']))
          Card(
            child: ListTile(
              leading: TimeChip(
                _s((e as Map)['time']),
                onTap: () => seek(e['time']),
              ),
              title: Text('${_s(e['type'])} · ${_s(e['speaker'])}'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [_Quote(e), SelectableText(_s(e['explanation']))],
              ),
              trailing: _FeedbackButton(
                () => feedback('${_s(e['type'])}: ${_s(e['quote'])}'),
              ),
            ),
          ),
        SectionTitle(t('gaps'), icon: Icons.warning_amber),
        _bullets(_list(logic['gaps']).map(_s)),
        SectionTitle(t('open_questions'), icon: Icons.help_outline),
        _bullets(_list(logic['open_questions']).map(_s)),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// The verbatim quote of a cited item, flagged when the app could not find
/// it in the transcript.
class _Quote extends StatelessWidget {
  const _Quote(this.e);
  final Map e;

  @override
  Widget build(BuildContext context) {
    final quote = _s(e['quote']);
    final unverified = e['verified'] == false;
    if (quote.isEmpty && !unverified) return const SizedBox.shrink();
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote.isNotEmpty)
            SelectableText(
              '“$quote”${e['seg'] != null ? '  #${e['seg']}' : ''}',
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          if (unverified)
            Tooltip(
              message: t('unverified_hint'),
              triggerMode: TooltipTriggerMode.tap,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.warning_amber, size: 16, color: error),
                  const SizedBox(width: 4),
                  Text(
                    t('unverified'),
                    style: TextStyle(color: error, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Tells the app that an item of the report is wrong, so it learns.
class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton(this.onPressed);
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: t('feedback'),
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.thumb_down_alt_outlined, size: 18),
    onPressed: onPressed,
  );
}

class _VerificationLine extends StatelessWidget {
  const _VerificationLine(this.v);
  final Map v;

  @override
  Widget build(BuildContext context) {
    final checked = (v['checked'] as num?)?.toInt() ?? 0;
    final ok = (v['verified'] as num?)?.toInt() ?? 0;
    if (checked == 0) return const SizedBox.shrink();
    final all = ok == checked;
    return Row(
      children: [
        Icon(
          all ? Icons.verified : Icons.fact_check_outlined,
          size: 18,
          color: all ? Colors.green : Colors.orange,
        ),
        const SizedBox(width: 6),
        Expanded(child: Text('${t('verified_count')}: $ok/$checked')),
      ],
    );
  }
}

class _TimelineTab extends StatelessWidget {
  const _TimelineTab({required this.m, required this.seek});
  final Meeting m;
  final void Function(Object?) seek;

  @override
  Widget build(BuildContext context) {
    final items = _list(m.analysis?['timeline']);
    if (items.isEmpty) return _empty();
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final e = items[i] as Map;
        final last = i == items.length - 1;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 48,
                child: Column(
                  children: [
                    const SizedBox(height: 14),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (!last)
                      Expanded(
                        child: Container(
                          width: 2,
                          color: scheme.outlineVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => seek(e['start']),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_s(e['start'])} – ${_s(e['end'])}',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: scheme.primary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _s(e['topic']),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(_s(e['summary'])),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TranscriptTab extends StatefulWidget {
  const _TranscriptTab({
    required this.m,
    required this.seek,
    required this.edit,
    required this.dismiss,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(int) edit;
  final void Function(Doubt) dismiss;

  @override
  State<_TranscriptTab> createState() => _TranscriptTabState();
}

class _TranscriptTabState extends State<_TranscriptTab> {
  /// Show only the lines worth a second listen.
  bool _onlyDoubts = false;

  static const _palette = [
    Colors.blue,
    Colors.teal,
    Colors.deepOrange,
    Colors.purple,
    Colors.brown,
    Colors.pink,
    Colors.indigo,
    Colors.green,
  ];

  static String _doubtLabel(Doubt d) => switch (d.kind) {
    'sound' => '${t('doubt_sound')}: ${d.text} → ${d.hint}?',
    'latin' => '${d.text} = ${d.hint}?',
    'unknown' => '${t('doubt_unknown')}: ${d.text}',
    _ => [
      t('doubt_unsure'),
      if (d.text.isNotEmpty) ': ${d.text}',
      if (d.hint.isNotEmpty) ' (${d.hint})',
    ].join(),
  };

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    if (m.segments.isEmpty) return _empty();
    final labels = m.segments.map((s) => s.speaker).toSet().toList()..sort();
    final byLine = <int, List<Doubt>>{};
    for (final d in m.doubts) {
      byLine.putIfAbsent(d.line, () => []).add(d);
    }
    final lines = [
      for (var i = 0; i < m.segments.length; i++)
        if (!_onlyDoubts || byLine.containsKey(i)) i,
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (byLine.isNotEmpty)
          Material(
            color: scheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: Row(
                children: [
                  Icon(Icons.hearing, color: scheme.onTertiaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t('doubt_count').replaceAll('{n}', '${byLine.length}'),
                      style: TextStyle(color: scheme.onTertiaryContainer),
                    ),
                  ),
                  FilterChip(
                    label: Text(t('doubt_only')),
                    selected: _onlyDoubts,
                    onSelected: (v) => setState(() => _onlyDoubts = v),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: lines.length,
            itemBuilder: (_, k) {
              final i = lines[k];
              final s = m.segments[i];
              final color =
                  _palette[labels.indexOf(s.speaker) % _palette.length];
              final doubts = byLine[i] ?? const <Doubt>[];
              return InkWell(
                onTap: () => widget.seek(s.start),
                onLongPress: () => widget.edit(i),
                child: Container(
                  decoration: doubts.isEmpty
                      ? null
                      : BoxDecoration(
                          border: Border(
                            left: BorderSide(color: scheme.tertiary, width: 3),
                          ),
                        ),
                  padding: EdgeInsets.fromLTRB(doubts.isEmpty ? 0 : 8, 6, 0, 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#${i + 1} · ${m.speakerNames[s.speaker] ?? '${t('speaker')} ${s.speaker}'} · ${fmtTime(s.start)}',
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(s.text),
                            if (s.original != null)
                              Text(
                                '${t('original_text')}: ${s.original}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      decoration: TextDecoration.lineThrough,
                                    ),
                              ),
                            if (doubts.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    for (final d in doubts)
                                      InputChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: Icon(
                                          d.kind == 'unsure'
                                              ? Icons.hearing
                                              : Icons.help_outline,
                                          size: 16,
                                        ),
                                        label: Text(
                                          _doubtLabel(d),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                        onPressed: () => widget.edit(i),
                                        deleteButtonTooltipMessage: t(
                                          'doubt_ok',
                                        ),
                                        onDeleted: () => widget.dismiss(d),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: t('dict_lookup'),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.translate, size: 18),
                        onPressed: () => showWordsInText(context, s.text),
                      ),
                      IconButton(
                        tooltip: t('edit_segment'),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => widget.edit(i),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
