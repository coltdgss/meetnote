import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../platform.dart';
import '../services/account.dart';
import '../services/docx.dart';
import '../services/edit_history.dart';
import '../services/sync.dart';
import '../services/story.dart';
import '../services/brief.dart';
import '../services/calendar.dart';
import '../services/email.dart';
import '../services/exec_report.dart';
import '../services/pack.dart' show safeFileName;
import '../services/pdf_export.dart';
import 'meeting_type_picker.dart';
import 'memo_screen.dart';
import 'prep_screen.dart';
import '../services/export.dart';
import '../services/improve.dart';
import '../services/ics.dart';
import '../services/vietnamese.dart';
import '../services/confirm.dart';
import '../services/follow_up.dart';
import '../services/learning.dart';
import '../services/mic_watch.dart';
import '../services/pipeline.dart';
import '../services/prompts.dart';
import '../services/ai_prompts.dart';
import '../services/my_prompts.dart';
import '../services/share_ai.dart';
import '../services/transcript_edit.dart';
import '../services/translate.dart';
import '../services/live_stt.dart' show canHearOnline, inSpans;
import '../services/llm.dart';
import '../services/usage.dart';
import '../services/verify.dart';
import '../settings.dart';
import '../projects.dart';
import '../services/project_memory.dart';
import '../storage.dart';
import 'ai_send.dart';
import 'dictionary_screen.dart';
import 'pack_dialog.dart';
import 'plans_screen.dart';
import 'projects_ui.dart';
import 'quick_confirm.dart';
import 'lang_board.dart';
import 'live_transcript_view.dart' show TranslationLine;
import 'out_lang_picker.dart';
import 'record_setup.dart' show meetingLangName, pickMeetingLang;
import 'speaker_offers.dart';
import 'speakers_screen.dart';
import 'transcript_feedback.dart';
import 'translate_ui.dart';
import 'record_screen.dart' show DraftSummary;
import 'report_ai.dart';
import 'widgets.dart';

part 'meeting/meeting_banners.dart';
part 'meeting/meeting_email_dialog.dart';
part 'meeting/meeting_export.dart';
part 'meeting/meeting_report_tabs.dart';
part 'meeting/meeting_transcript_tab.dart';

List _list(Object? v) => v is List ? v : const [];
String _s(Object? v) => v == null ? '' : '$v'.trim();

class MeetingScreen extends StatefulWidget {
  const MeetingScreen({
    super.key,
    required this.meetingId,
    this.shareOnOpen = false,
  });
  final String meetingId;

  /// Opens the share sheet once the meeting is loaded (the Share button of
  /// the "report ready" notification).
  final bool shareOnOpen;

  /// Meetings on screen now: no "report ready" toast for these.
  static final List<String> openIds = [];

  @override
  State<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends State<MeetingScreen> with _MeetingExport {
  @override
  Meeting? _m;
  final _player = AudioPlayer();
  bool _audioReady = false;

  /// The user's edits in this visit, so the latest ones can be undone.
  final _history = EditHistory();

  @override
  void initState() {
    super.initState();
    MeetingScreen.openIds.add(widget.meetingId);
    Pipeline.instance.markSeen(widget.meetingId);
    Pipeline.instance.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    MeetingScreen.openIds.remove(widget.meetingId);
    Pipeline.instance.removeListener(_load);
    // A report that arrived while it was open is not "new".
    Pipeline.instance.markSeen(widget.meetingId);
    _player.dispose();
    super.dispose();
  }

  bool _sharedOnOpen = false;

  /// Another phone's copy of this meeting, edited there at the same time
  /// as here: the user chooses which one to keep.
  Meeting? _other;

  Future<void> _resolveConflict({required bool keepMine}) async {
    await MeetingStore.instance.resolveConflict(
      widget.meetingId,
      keepMine: keepMine,
    );
    _other = null;
    await _load();
  }

  Future<void> _load() async {
    final m = await MeetingStore.instance.load(widget.meetingId);
    if (!mounted || m == null) return;
    final other = await MeetingStore.instance.otherCopy(m.id);
    if (!mounted) return;
    setState(() {
      _m = m;
      _other = other;
    });
    unawaited(_findQuestions(m));
    if (widget.shareOnOpen &&
        !_sharedOnOpen &&
        (m.analysis != null || m.segments.isNotEmpty)) {
      _sharedOnOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _share();
      });
    }
    if (!_audioReady) {
      try {
        await _player.setFilePath(await MeetingStore.instance.audioPath(m));
        if (mounted) setState(() => _audioReady = true);
      } catch (_) {
        // Audio missing or unsupported: the report is still readable.
      }
    }
  }

  /// Brings back audio that was removed to free space, in the background.
  Future<void> _restoreAudio() async {
    final m = _m!;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(t('audio_restoring'))));
    try {
      await SyncService.instance.restoreAudio(m);
      await _player.setFilePath(await MeetingStore.instance.audioPath(m));
      messenger.hideCurrentSnackBar();
      if (mounted) setState(() => _audioReady = true);
    } catch (e) {
      debugPrint('audio restore failed: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t('audio_restore_failed'))));
    }
  }

  Future<void> _seek(Object? time) async {
    final sec = parseTime(time);
    if (sec == null || !_audioReady) return;
    await _player.seek(Duration(milliseconds: (sec * 1000).round()));
    _player.play();
  }

  /// Keeps a copy of the meeting before an edit called [what].
  void _remember(String what) => _history.record(
    _m!,
    what,
    report: Pipeline.instance.reportRun(_m!.id),
    transcript: Pipeline.instance.transcriptRun(_m!.id),
  );

  /// Says the edit is saved, with an Undo button.
  void _showUndo(String message, {VoidCallback? alsoUndo}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(message),
          action: SnackBarAction(
            label: t('undo'),
            onPressed: () {
              alsoUndo?.call();
              _undo();
            },
          ),
        ),
      );
  }

  /// Takes back the latest edit.
  Future<void> _undo() async {
    final what = _history.lastLabel;
    final report = _history.lastReport;
    final transcript = _history.lastTranscript;
    final before = _history.undo();
    final cur = _m;
    if (before == null || cur == null) return;
    // Into the same object: while the meeting is processed, the pipeline
    // saves this one too.
    applyUndo(
      cur,
      before,
      reportChanged: report != Pipeline.instance.reportRun(cur.id),
      transcriptChanged: transcript != Pipeline.instance.transcriptRun(cur.id),
    );
    await MeetingStore.instance.save(cur);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text('${t('undone')}: $what'),
        ),
      );
  }

  Future<void> _rename() async {
    final m = _m!;
    final name = await askMeetingName(context, m);
    if (name == null) return;
    _remember(t('rename'));
    m.title = name;
    await MeetingStore.instance.save(m);
    await _load();
    _showUndo(t('edit_saved'));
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
    _remember(t('mark_checked'));
    m.doubts.remove(d);
    await MeetingStore.instance.save(m);
    if (mounted) setState(() {});
    _showUndo(t('edit_saved'));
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
    _remember(t('edit_segment'));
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
      await Improve.instance.corrected(m, seg, fix.wrong, fix.right);
    }
    transcriptChanged(m);
    await MeetingStore.instance.save(m);
    if (!mounted) return;
    setState(() {});
    final msg = fix == null
        ? t('edited_reanalyze')
        : '${t('learned_fix')}: “${fix.wrong}” → “${fix.right}”. '
              '${more > 0 ? '${t('fixed_more').replaceAll('{n}', '$more')} ' : ''}'
              '${t('edited_reanalyze')}';
    // Undo also forgets the fix it taught.
    _showUndo(
      msg,
      alsoUndo: fix == null
          ? null
          : () {
              s.setLearnedFixes(Map.of(s.learnedFixes)..remove(fix.wrong));
              Improve.instance.drop(fix.wrong, fix.right);
            },
    );
  }

  /// Deletes, merges or splits lines, then saves. [what] names the edit
  /// for Undo.
  Future<void> _changeLines(
    String what,
    void Function(Meeting) change, {
    bool tell = true,
  }) async {
    final m = _m!;
    _remember(what);
    change(m);
    await MeetingStore.instance.save(m);
    if (mounted) setState(() {});
    if (tell) _showUndo(t('edit_saved'));
  }

  bool _hearingAgain = false;

  /// Has the online service transcribe a part the device heard.
  Future<void> _hearOnline(MicGap span) async {
    if (_hearingAgain) return;
    setState(() => _hearingAgain = true);
    try {
      final heard = _m!;
      final lines = await hearSpanOnline(heard, span);
      if (!mounted) {
        // The user went on to another page: kept all the same.
        final m = await MeetingStore.instance.load(heard.id);
        if (m == null || Pipeline.instance.isRunning(m.id)) return;
        replaceSpan(m, span, lines);
        await MeetingStore.instance.save(m);
        return;
      }
      await _changeLines(
        t('rehear_online').replaceAll('{p}', providerLabel(_m!.liveStt!)),
        (m) => replaceSpan(m, span, lines),
      );
    } catch (e) {
      debugPrint('part not transcribed again: $e');
      if (!mounted) return;
      final why = '$e'.contains('rehear_failed')
          ? t('rehear_failed')
          : '$e'.contains('heard_again_before')
          ? t('rehear_done')
          : '$e'.contains('other_device')
          ? t('rehear_other_device')
          : friendlyError('$e');
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(why)));
    } finally {
      if (mounted) setState(() => _hearingAgain = false);
    }
  }

  /// Deletes at once: Undo brings the line back.
  Future<void> _deleteLine(int i) =>
      _changeLines(t('delete_line'), (m) => deleteLine(m, i));

  /// Lets the user put the cursor where line [i] should be cut in two.
  Future<void> _splitLine(int i) async {
    final text = _m!.segments[i].text;
    final c = TextEditingController(text: text)
      ..selection = TextSelection.collapsed(offset: text.length ~/ 2);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${t('split_line')} #${i + 1}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('split_hint'), style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextField(
              controller: c,
              autofocus: true,
              readOnly: true,
              showCursor: true,
              maxLines: null,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('split_here')),
          ),
        ],
      ),
    );
    final at = c.selection.baseOffset;
    disposeAfterDialog(c);
    if (ok != true || at <= 0 || at >= text.length) return;
    await _changeLines(
      t('split_line'),
      (m) => splitLine(m, i, at),
      tell: false,
    );
    if (mounted) _changeSpeaker(i + 1);
  }

  /// Shows the cited line with its neighbours, to check the report against
  /// what was really said and to fix the transcript right there.
  Future<void> _showLine(Object? seg) async {
    final m = _m!;
    final n = (seg is num ? seg.toInt() : int.tryParse('$seg') ?? 0) - 1;
    if (n < 0 || n >= m.segments.length) return;
    final speakers = {for (final s in meetingSpeakers(m)) s.label: s};
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  t('cited_line'),
                  style: Theme.of(c).textTheme.titleMedium,
                ),
              ),
              for (var i = n - 1; i <= n + 1; i++)
                if (i >= 0 && i < m.segments.length)
                  ListTile(
                    selected: i == n,
                    selectedTileColor: Theme.of(c).colorScheme.primaryContainer
                        .withValues(alpha: .4),
                    leading: SpeakerAvatar(
                      speakers[m.segments[i].speaker]!,
                      size: 30,
                    ),
                    title: Text(m.segments[i].text),
                    subtitle: Text(
                      '${speakers[m.segments[i].speaker]!.display} · '
                      '${fmtTime(m.segments[i].start)} · #${i + 1}',
                    ),
                    onTap: () => _seek(m.segments[i].start),
                    trailing: IconButton(
                      tooltip: t('edit_segment'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () {
                        Navigator.pop(c);
                        _editSegment(i);
                      },
                    ),
                  ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: FilledButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  label: Text(t('play_from_here')),
                  onPressed: () => _seek(m.segments[n].start),
                ),
              ),
            ],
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

  /// Questions still to answer about this meeting (see confirmQuestions).
  List<ConfirmQuestion> _questions = const [];

  Future<void> _findQuestions(Meeting m) async {
    var found = const <ConfirmQuestion>[];
    if (m.toConfirm && m.segments.isNotEmpty) {
      try {
        await ProjectStore.instance.load();
        final all = await MeetingStore.instance.list();
        found = confirmQuestions(
          m,
          others: all.where((x) => x.id != m.id),
          tree: ProjectStore.instance.tree,
        );
      } catch (e) {
        debugPrint('quick questions skipped: $e');
      }
    }
    if (mounted) setState(() => _questions = found);
  }

  /// The quick questions: taps only, applied together and undoable.
  Future<void> _confirm() async {
    final m = _m!;
    _remember(t('confirm_title'));
    await _player.pause();
    if (!mounted) return;
    final done = await showQuickConfirm(
      context,
      m,
      _questions,
      play: _audioReady ? _seek : null,
      stop: _player.pause,
    );
    await _player.pause();
    if (done == null) {
      _history.discardLast();
      return;
    }
    final r = await applyAnswers(m, done.answers, note: displayTitle(m));
    if (done.finished) m.toConfirm = false;
    // The report was written with the old names and words.
    if (r.names + r.words > 0) transcriptChanged(m);
    await MeetingStore.instance.save(m);
    await _load();
    if (!r.any) {
      _history.discardLast();
      return;
    }
    _showUndo(
      [
        if (r.names > 0) t('confirm_names').replaceAll('{n}', '${r.names}'),
        if (r.voices > 0) t('confirm_voices').replaceAll('{n}', '${r.voices}'),
        if (r.words > 0) t('confirm_words').replaceAll('{n}', '${r.words}'),
        if (r.project) t('confirm_filed'),
      ].join(' · '),
      alsoUndo: r.fixes.isEmpty
          ? null
          : () {
              final s = Settings.instance;
              s.setLearnedFixes(
                Map.of(s.learnedFixes)
                  ..removeWhere((k, _) => r.fixes.contains(k)),
              );
            },
    );
  }

  Future<void> _dismissConfirm() async {
    final m = _m!;
    setState(() {
      m.toConfirm = false;
      _questions = const [];
    });
    await MeetingStore.instance.save(m);
  }

  /// Ticks a to-do of the report, or takes the tick back.
  Future<void> _tickTodo(String text, bool done) async {
    final m = _m!;
    if (!markTodo(m, text, done)) return;
    setState(() {});
    await MeetingStore.instance.save(m);
  }

  Future<void> _renameSpeakers() async {
    final m = _m;
    if (m == null || m.segments.isEmpty) return;
    _remember(t('speakers_title'));
    final changed = await editSpeakers(context, m, play: _seek);
    if (changed != true) {
      _history.discardLast();
      return;
    }
    await _load();
    _showUndo(t('edit_saved'));
  }

  /// Moves one line to another speaker, or to a new one.
  Future<void> _changeSpeaker(int i) async {
    final m = _m!;
    final speakers = meetingSpeakers(m);
    final current = m.segments[i].speaker;
    final label = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('change_speaker')),
        children: [
          for (final s in speakers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, s.label),
              child: Row(
                children: [
                  SpeakerAvatar(s),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s.display)),
                  if (s.label == current) const Icon(Icons.check, size: 18),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, ''),
            child: Row(
              children: [
                const Icon(Icons.person_add_alt, size: 28),
                const SizedBox(width: 12),
                Text(t('new_speaker')),
              ],
            ),
          ),
        ],
      ),
    );
    if (label == null || label == current) return;
    var target = label;
    if (target.isEmpty) {
      final used = speakers.map((s) => s.label).toSet();
      target = [
        for (var c = 65; c < 91; c++) String.fromCharCode(c),
      ].firstWhere((l) => !used.contains(l), orElse: () => 'Z${used.length}');
    }
    _remember(t('change_speaker'));
    m.segments[i] = m.segments[i].withSpeaker(target);
    transcriptChanged(m);
    await MeetingStore.instance.save(m);
    await _load();
    if (label.isEmpty && mounted) {
      _renameSpeakers();
    } else {
      if (mounted) await SpeakerOffers.corrected(context, m);
      if (!mounted) return;
      _showUndo(t('edit_saved'));
    }
  }

  /// A small title over a group of the ⋮ menu; it cannot be picked.
  PopupMenuItem<String> _menuHeader(String text) => PopupMenuItem<String>(
    enabled: false,
    height: 32,
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String text, {
    bool enabled = true,
  }) => PopupMenuItem<String>(
    value: value,
    enabled: enabled,
    height: isDesktop ? 40 : kMinInteractiveDimension,
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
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
    try {
      await MeetingStore.instance.trash(widget.meetingId);
    } catch (e) {
      debugPrint('delete failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('trash_failed'))));
      return;
    }
    // The list shows the undo: this page is gone by then.
    if (mounted) Navigator.of(context).pop(true);
  }

  /// Lets the user pick quick / deep / expert for this run.
  /// Picks the analysis mode and summary template, then runs only when the
  /// user presses the button: a new run replaces the report and costs API.
  Future<void> _chooseModeAndRun({required bool transcribe}) async {
    final m = _m!;
    final s = Settings.instance;
    var mode = s.analysisMode;
    var type = m.meetingType ?? s.meetingType;
    var lang = m.outputLang ?? s.outputLang;
    if (!isReportLang(lang)) lang = 'vi';
    // A new transcript is made in the language spoken in this meeting.
    var spoken = m.meetingLang ?? s.meetingLang;
    if (spokenParts(spoken).isEmpty) spoken = 'auto';
    final replaces =
        m.analysis != null || (transcribe && m.segments.isNotEmpty);
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(t('choose_mode')),
          scrollable: true,
          contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final k in const ['quick', 'deep', 'expert'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    k == mode
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(t('mode_$k')),
                  subtitle: Text(t('mode_${k}_desc')),
                  onTap: () => set(() => mode = k),
                ),
              if (transcribe) ...[
                const SizedBox(height: 8),
                LangField(
                  key: const ValueKey('run-meeting-lang'),
                  label: t('meeting_lang'),
                  value: meetingLangName(spoken),
                  onTap: () async {
                    final v = await pickMeetingLang(
                      c,
                      t('meeting_lang'),
                      spoken,
                    );
                    if (v != null && c.mounted) set(() => spoken = v);
                  },
                ),
                const SizedBox(height: 4),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: type,
                decoration: InputDecoration(
                  labelText: t('meeting_type'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final k in meetingTypes)
                    DropdownMenuItem(value: k, child: Text(t('type_$k'))),
                ],
                onChanged: (v) => set(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              LangField(
                key: const ValueKey('run-report-lang'),
                label: t('report_lang'),
                value: reportLangName(lang),
                onTap: () async {
                  final v = await pickReportLang(c, lang);
                  if (v != null && c.mounted) set(() => lang = v);
                },
              ),
              if (replaces)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    // A new transcript also drops the user's line edits.
                    t(
                      transcribe && m.segments.isNotEmpty
                          ? 'retranscribe_confirm'
                          : 'rerun_note',
                    ),
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t(transcribe ? 'process_now' : 'reanalyze')),
            ),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final langChanged = lang != (m.outputLang ?? s.outputLang);
    final spokenChanged =
        transcribe && spoken != (m.meetingLang ?? s.meetingLang);
    if (type != (m.meetingType ?? s.meetingType) ||
        langChanged ||
        spokenChanged) {
      setState(() {
        m.meetingType = type;
        if (langChanged) m.outputLang = lang;
        if (spokenChanged) m.setMeetingLang(spoken);
      });
      await MeetingStore.instance.save(m);
    }
    Pipeline.instance.process(
      widget.meetingId,
      transcribe: transcribe,
      mode: mode,
    );
  }

  /// Chooses the language spoken in this meeting (undoable). With a
  /// transcript already made, opens the run dialog to transcribe again in
  /// the new language; that costs API, so it waits for the button.
  Future<void> _changeMeetingLang() async {
    final m = _m!;
    final current = m.meetingLang ?? Settings.instance.meetingLang;
    final v = await pickMeetingLang(context, t('meeting_lang'), current);
    if (v == null || v == current || !mounted) return;
    _remember(t('meeting_lang'));
    setState(() => m.setMeetingLang(v));
    await MeetingStore.instance.save(m);
    if (!mounted) return;
    _showUndo(t('meeting_lang_saved'));
    if (m.segments.isEmpty ||
        Pipeline.instance.running[m.id] != null ||
        SyncService.instance.isOffloaded(m)) {
      return;
    }
    _chooseModeAndRun(transcribe: true);
  }

  /// Languages offered when another one seems to have been spoken: those the
  /// user mixes, then Japanese and English.
  List<String> _otherLangs(Meeting m) {
    final now = spokenParts(m.wholeLang ?? Settings.instance.meetingLang);
    return [
      for (final l in {...mixParts(Settings.instance.mixLang), 'ja', 'en'})
        if (!now.contains(l)) l,
    ];
  }

  /// [code] was spoken too: adds it to the meeting's languages (undoable)
  /// and opens the run dialog to transcribe again.
  Future<void> _addLang(String code) async {
    final m = _m!;
    final now = spokenParts(m.wholeLang ?? Settings.instance.meetingLang);
    _remember(t('meeting_lang'));
    setState(() => m.setMeetingLang(mixCode([...now, code])));
    await MeetingStore.instance.save(m);
    if (mounted) _chooseModeAndRun(transcribe: true);
  }

  Future<void> _dismissOtherLang() async {
    final m = _m!;
    setState(() => m.otherLangDismissed = true);
    await MeetingStore.instance.save(m);
  }

  /// Chooses the summary template for this meeting and, when it already
  /// has a report, offers to analyse it again with the new one.
  Future<void> _changeType() async {
    final m = _m!;
    final current = m.meetingType ?? Settings.instance.meetingType;
    final type = await pickMeetingType(context, current);
    if (type == null || type == current || !mounted) return;
    setState(() => m.meetingType = type);
    await MeetingStore.instance.save(m);
    if (!mounted || m.analysis == null || m.segments.isEmpty) return;
    if (Pipeline.instance.running[m.id] != null) return;
    // The analysis dialog explains the change and waits for the button.
    _chooseModeAndRun(transcribe: false);
  }

  /// Shows or changes what was prepared for this meeting and, when it
  /// already has a report, offers to analyse it again with it.
  Future<void> _editPrep() async {
    final m = _m!;
    final p = await showMeetingPrep(context, m.prep ?? MeetingPrep());
    if (p == null || !mounted) return;
    final before = jsonEncode(m.prep?.toJson() ?? const {});
    if (jsonEncode(p.toJson()) == before) return;
    setState(() {
      m.prep = p.isEmpty ? null : p;
      if (m.attendees.isEmpty) m.attendees = p.attendees;
    });
    await MeetingStore.instance.save(m);
    if (!mounted || m.analysis == null || m.segments.isEmpty) return;
    if (Pipeline.instance.running[m.id] != null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('prep_edit_after'))));
    _chooseModeAndRun(transcribe: false);
  }

  void _onMenu(String v) {
    final m = _m!;
    switch (v) {
      case 'files':
        _sendFiles();
      case 'brief':
        _shareBrief();
      case 'memo':
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => MemoScreen(meeting: m, openLine: _showLine),
          ),
        );
      case 'email':
        _email();
      case 'share_ics':
        _shareIcs();
      case 'exec_report':
        _sendExec(pdf: false);
      case 'chat_app':
        _pickAiReport();
      case 'meeting_type':
        _changeType();
      case 'prep':
        _editPrep();
      case 'meeting_lang':
        _changeMeetingLang();
      case 'link_event':
        _linkEvent();
      case 'speakers':
        _renameSpeakers();
      case 'reanalyze':
        _chooseModeAndRun(transcribe: false);
      case 'feedback':
        _feedback();
      case 'report_ai':
        reportAi(
          context,
          place: 'report',
          text: plainAiText([m.analysis?['overview'], m.analysis?['summary']]),
        );
      case 'retranscribe':
        // Asks the spoken language too, and says that the
        // transcript is replaced; runs on the button only.
        _chooseModeAndRun(transcribe: true);
      case 'rename':
        _rename();
      case 'move':
        moveMeetingsToProject(context, [m.id]);
      case 'delete':
        _delete();
    }
  }

  // The ⋮ menu, grouped by what the user wants to do. "Send quickly" is the
  // send icon on the bar, so it is not repeated here.

  List<PopupMenuEntry<String>> _infoItems(Meeting m) => [
    _menuHeader(t('menu_info')),
    _menuItem('rename', Icons.edit_outlined, t('rename')),
    _menuItem(
      'meeting_type',
      Icons.category_outlined,
      '${t('meeting_type')}: '
          '${t('type_${m.meetingType ?? Settings.instance.meetingType}')}',
    ),
    _menuItem(
      'meeting_lang',
      Icons.translate,
      '${t('meeting_lang')}: '
          '${meetingLangName(m.meetingLang ?? Settings.instance.meetingLang)}',
    ),
    _menuItem(
      'prep',
      Icons.assignment_outlined,
      m.prep == null
          ? t('prep_title')
          : '${t('prep_title')}: ${prepSummary(m.prep)}',
    ),
    _menuItem(
      'speakers',
      Icons.record_voice_over_outlined,
      t('rename_speakers'),
      enabled: m.segments.isNotEmpty,
    ),
    _menuItem('link_event', Icons.event_outlined, t('link_event')),
  ];

  List<PopupMenuEntry<String>> _viewItems(Meeting m) => [
    _menuHeader(t('menu_view')),
    _menuItem(
      'brief',
      Icons.short_text,
      t('brief'),
      enabled: m.analysis != null,
    ),
    _menuItem(
      'memo',
      Icons.table_chart_outlined,
      t('memo'),
      enabled: m.segments.isNotEmpty,
    ),
  ];

  List<PopupMenuEntry<String>> _sendItems(Meeting m) => [
    _menuHeader(t('menu_send')),
    _menuItem(
      'files',
      Icons.file_present_outlined,
      t('send_files'),
      enabled: m.analysis != null || m.segments.isNotEmpty,
    ),
    _menuItem(
      'email',
      Icons.mail_outline,
      t('send_email'),
      enabled: m.analysis != null || m.segments.isNotEmpty,
    ),
    _menuItem(
      'share_ics',
      Icons.event_available_outlined,
      t('share_ics'),
      enabled: m.analysis != null,
    ),
    if (isPlayEdition)
      _menuItem(
        'exec_report',
        Icons.assignment_ind_outlined,
        t('exec_report'),
        enabled: execOf(m) != null,
      ),
    _menuItem(
      'chat_app',
      Icons.forum_outlined,
      t('chat_app'),
      enabled: m.segments.isNotEmpty,
    ),
  ];

  List<PopupMenuEntry<String>> _redoItems(Meeting m) {
    final running = Pipeline.instance.running[m.id];
    return [
      _menuHeader(t('menu_redo')),
      _menuItem(
        'reanalyze',
        Icons.auto_awesome_outlined,
        t('reanalyze'),
        enabled: running == null && m.segments.isNotEmpty,
      ),
      _menuItem(
        'retranscribe',
        Icons.hearing_outlined,
        t('retranscribe'),
        enabled: running == null && !SyncService.instance.isOffloaded(m),
      ),
      _menuItem(
        'feedback',
        Icons.rate_review_outlined,
        t('feedback'),
        enabled: m.analysis != null,
      ),
      if (isPlayEdition)
        _menuItem(
          'report_ai',
          Icons.flag_outlined,
          t('air_button'),
          enabled: m.analysis != null,
        ),
    ];
  }

  List<PopupMenuEntry<String>> _manageItems() => [
    _menuHeader(t('menu_manage')),
    _menuItem('move', Icons.drive_file_move_outlined, t('move_to_project')),
    _menuItem('delete', Icons.delete_outline, t('delete')),
  ];

  /// A group of the menu as its own button, on a computer: the whole menu
  /// is longer than a laptop screen is high. Narrow windows show the icon.
  Widget _menuButton(
    IconData icon,
    String text,
    List<PopupMenuEntry<String>> Function() items, {
    required bool named,
  }) => PopupMenuButton<String>(
    tooltip: named ? '' : text,
    position: PopupMenuPosition.under,
    onSelected: _onMenu,
    itemBuilder: (_) => items(),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          if (named) ...[
            const SizedBox(width: 8),
            Text(text, style: Theme.of(context).textTheme.labelLarge),
          ],
          const Icon(Icons.arrow_drop_down, size: 20),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) {
      return const Scaffold(
        body: Readable(child: Center(child: CircularProgressIndicator())),
      );
    }
    final running = Pipeline.instance.running[m.id];
    final split = isDesktop;
    final named = MediaQuery.sizeOf(context).width >= 900;
    return CallbackShortcuts(
      bindings: {
        // Ctrl+Z on Windows takes back the latest edit.
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
      },
      child: Focus(
        autofocus: true,
        child: DefaultTabController(
          length: 5,
          // Only a transcript yet (no AI key): open it rather than an
          // empty summary.
          initialIndex: m.analysis == null && m.segments.isNotEmpty
              ? 4
              // The report for the director first, once there is one; the
              // commercial edition also offers there to write it.
              : execOf(m) != null || (isPlayEdition && !_needsPremium(m))
              ? 0
              : 1,
          child: Scaffold(
            appBar: AppBar(
              // The pencil shows that the name can be changed with a tap.
              title: InkWell(
                key: const ValueKey('meeting_title'),
                onTap: _rename,
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          displayTitle(m),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      // Beside many buttons the name has the room.
                      if (box.maxWidth >= 72) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_outlined,
                          size: 18,
                          semanticLabel: t('rename'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                if (_history.canUndo)
                  IconButton(
                    tooltip: '${t('undo')}: ${_history.lastLabel}',
                    icon: const Icon(Icons.undo),
                    onPressed: _undo,
                  ),
                // One tap: the meeting with an explanation for each part
                // of its story, to email, Zalo, Drive...
                if (m.analysis != null || m.segments.isNotEmpty)
                  IconButton(
                    tooltip: t('share_story'),
                    icon: const Icon(Icons.send_outlined),
                    onPressed: _shareStory,
                  ),
                if (split) ...[
                  _menuButton(
                    Icons.ios_share,
                    t('menu_send'),
                    () => _sendItems(m).skip(1).toList(),
                    named: named,
                  ),
                  _menuButton(
                    Icons.auto_awesome_outlined,
                    t('menu_redo'),
                    () => _redoItems(m).skip(1).toList(),
                    named: named,
                  ),
                ],
                PopupMenuButton<String>(
                  onSelected: _onMenu,
                  itemBuilder: (_) => [
                    ..._infoItems(m),
                    const PopupMenuDivider(),
                    ..._viewItems(m),
                    if (!split) ...[
                      const PopupMenuDivider(),
                      ..._sendItems(m),
                      const PopupMenuDivider(),
                      ..._redoItems(m),
                    ],
                    const PopupMenuDivider(),
                    ..._manageItems(),
                  ],
                ),
              ],
              bottom: TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: t('tab_exec')),
                  Tab(text: t('tab_summary')),
                  Tab(text: t('tab_logic')),
                  Tab(text: t('tab_timeline')),
                  Tab(text: t('tab_transcript')),
                ],
              ),
            ),
            bottomNavigationBar: m.segments.isEmpty
                ? null
                : AiSendBar(
                    report: _aiReport,
                    sent: _aiSent,
                    // Its own report is there: nothing left to do.
                    quiet: isPlayEdition && m.analysis != null,
                    onPick: _pickAiReport,
                    onSend: _sendToAi,
                    onChangeApp: _changeAiApp,
                    kept: _aiPicked == null,
                  ),
            body: Readable(
              child: SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, area) => Column(
                    children: [
                      if (_audioReady)
                        _PlayerBar(player: _player)
                      else if (SyncService.instance.isOffloaded(m))
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.cloud_outlined),
                          title: Text(t('audio_on_drive')),
                          trailing: TextButton(
                            onPressed: _restoreAudio,
                            child: Text(t('audio_restore')),
                          ),
                        ),
                      // The bars scroll rather than push the report off a small
                      // screen, above all while the keyboard is open.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: area.maxHeight / 2,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_other case final other?)
                                _ConflictBanner(
                                  mine: m,
                                  other: other,
                                  onChoose: running != null
                                      ? null
                                      : _resolveConflict,
                                ),
                              if (running != null)
                                ListTile(
                                  leading: const CircularProgressIndicator(),
                                  title: Text(t('step_$running')),
                                  // Nothing to wait for here: it goes on in the background.
                                  subtitle: Text(t('processing_background')),
                                )
                              else if (m.status == MeetingStatus.error)
                                _ErrorBanner(
                                  error: m.error ?? '',
                                  onRetry: () => Pipeline.instance.process(
                                    m.id,
                                    transcribe: m.needsTranscript,
                                  ),
                                )
                              else if (m.analysisStale && m.analysis != null)
                                Material(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .secondaryContainer,
                                  child: ListTile(
                                    leading: const Icon(Icons.edit_note),
                                    title: Text(t('stale_report')),
                                    trailing: FilledButton(
                                      onPressed: () =>
                                          _chooseModeAndRun(transcribe: false),
                                      child: Text(t('reanalyze')),
                                    ),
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
                                    onPressed: () =>
                                        _chooseModeAndRun(transcribe: true),
                                    child: Text(t('process_now')),
                                  ),
                                ),
                              if (running == null &&
                                  m.status == MeetingStatus.done &&
                                  _questions.isNotEmpty)
                                _ConfirmBanner(
                                  count: _questions.length,
                                  onStart: _confirm,
                                  onDismiss: _dismissConfirm,
                                ),
                              if (running == null &&
                                  m.status == MeetingStatus.done &&
                                  !m.otherLangDismissed &&
                                  !SyncService.instance.isOffloaded(m))
                                if (otherSpeech(
                                      m,
                                      Settings.instance.meetingLang,
                                    )
                                    case final found when found.isNotEmpty)
                                  _OtherLangBanner(
                                    windows: found,
                                    choices: _otherLangs(m),
                                    onPick: _addLang,
                                    onMore: _changeMeetingLang,
                                    onDismiss: _dismissOtherLang,
                                  ),
                              if (silentGaps(m) case final gaps
                                  when gaps.isNotEmpty)
                                _MicGapsBanner(gaps: gaps, seek: _seek),
                              if (m.deviceSpans.isNotEmpty &&
                                  m.segments.isNotEmpty)
                                _DeviceSpansBanner(
                                  spans: m.deviceSpans,
                                  seek: _seek,
                                  provider: canHearOnline(Settings.instance, m)
                                      ? m.liveStt
                                      : null,
                                  busy:
                                      _hearingAgain ||
                                      Pipeline.instance.isRunning(m.id),
                                  onAgain: _hearOnline,
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _ExecTab(m: m, seek: _seek, send: _sendExec),
                            _SummaryTab(
                              m: m,
                              seek: _seek,
                              open: _showLine,
                              tick: _tickTodo,
                            ),
                            _LogicTab(
                              m: m,
                              seek: _seek,
                              open: _showLine,
                              feedback: _feedback,
                            ),
                            _TimelineTab(m: m, seek: _seek),
                            _TranscriptTab(
                              m: m,
                              seek: _seek,
                              renameSpeakers: _renameSpeakers,
                              changeSpeaker: _changeSpeaker,
                              edit: _editSegment,
                              dismiss: _dismissDoubt,
                              delete: _deleteLine,
                              merge: (i) => _changeLines(
                                t('merge_next'),
                                (m) => mergeWithNext(m, i),
                              ),
                              split: _splitLine,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
