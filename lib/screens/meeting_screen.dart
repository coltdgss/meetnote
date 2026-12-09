import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/docx.dart';
import '../services/edit_history.dart';
import '../services/calendar.dart';
import '../services/email.dart';
import '../services/pdf_export.dart';
import 'meeting_type_picker.dart';
import '../services/export.dart';
import '../services/ics.dart';
import '../services/learning.dart';
import '../services/pipeline.dart';
import '../services/prompts.dart';
import '../services/transcript_edit.dart';
import '../services/usage.dart';
import '../services/verify.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary_screen.dart';
import 'projects_ui.dart';
import 'speakers_screen.dart';
import 'transcript_feedback.dart';
import 'record_screen.dart' show DraftSummary;
import 'widgets.dart';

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

class _MeetingScreenState extends State<MeetingScreen> {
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

  Future<void> _load() async {
    final m = await MeetingStore.instance.load(widget.meetingId);
    if (!mounted || m == null) return;
    setState(() => _m = m);
    if (widget.shareOnOpen && !_sharedOnOpen && m.analysis != null) {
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

  Future<void> _seek(Object? time) async {
    final sec = parseTime(time);
    if (sec == null || !_audioReady) return;
    await _player.seek(Duration(milliseconds: (sec * 1000).round()));
    _player.play();
  }

  /// Keeps a copy of the meeting before an edit called [what].
  void _remember(String what) => _history.record(_m!, what);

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
    final before = _history.undo();
    if (before == null) return;
    await MeetingStore.instance.save(before);
    if (!mounted) return;
    setState(() => _m = before);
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
    final c = TextEditingController(text: displayTitle(m));
    final v = await _prompt(t('rename'), [c]);
    if (v != true || c.text.trim().isEmpty || c.text.trim() == m.title) return;
    _remember(t('rename'));
    m.title = c.text.trim();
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
          : () => s.setLearnedFixes(Map.of(s.learnedFixes)..remove(fix.wrong)),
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
      _showUndo(t('edit_saved'));
    }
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
    final again = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('meeting_type_reanalyze')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('reanalyze')),
          ),
        ],
      ),
    );
    if (again == true && mounted) _chooseModeAndRun(transcribe: false);
  }

  /// Lets the user pick the calendar event of the meeting's day, then
  /// takes its name (unless the user named the meeting) and its people.
  Future<void> _linkEvent() async {
    final m = _m!;
    final messenger = ScaffoldMessenger.of(context);
    if (!Settings.instance.calendarLink) {
      messenger.showSnackBar(SnackBar(content: Text(t('calendar_off'))));
      return;
    }
    final day = DateTime(m.createdAt.year, m.createdAt.month, m.createdAt.day);
    final events = CalendarService.instance.events(
      day,
      day.add(const Duration(days: 1)),
    );
    final e = await showDialog<CalendarEvent>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('link_event')),
        children: [
          FutureBuilder<List<CalendarEvent>>(
            future: events,
            builder: (c, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('calendar_failed')),
                );
              }
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: LinearProgressIndicator(),
                );
              }
              final list = snap.data!.where((e) => !e.allDay).toList();
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('no_events')),
                );
              }
              String hm(DateTime d) =>
                  '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final e in list)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, e),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.title.isEmpty ? '—' : e.title),
                        subtitle: Text(
                          '${hm(e.start)}–${hm(e.end)}'
                          '${e.attendees.isEmpty ? '' : ' · ${e.attendees.length} ${t('attendees').toLowerCase()}'}',
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
    if (e == null || !mounted) return;
    setState(() => applyEvent(m, e));
    await MeetingStore.instance.save(m);
  }

  void _share() {
    final m = _m!;
    SharePlus.instance.share(
      ShareParams(text: meetingMarkdown(m), subject: displayTitle(m)),
    );
  }

  /// Sends the transcript with analysis instructions to a chat app the
  /// user already pays for (Claude, Gemini, ChatGPT): their subscriptions
  /// come without an API key, so this is how they analyse at no API cost.
  Future<void> _shareToChatApp() async {
    final m = _m!;
    final s = Settings.instance;
    final prompt = chatAppAnalysisPrompt(
      s.outputLang,
      meetingType: m.meetingType ?? s.meetingType,
      customTemplate: s.customTemplate,
    );
    final text = '$prompt\n\n${transcriptForPrompt(m, glossary: s.glossary)}';
    await Clipboard.setData(ClipboardData(text: prompt));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('chat_app_hint'))));
    }
    await _shareFile('${_fileName(m)} - transcript.txt', utf8Bytes(text));
  }

  /// Shares the report as a Word file.
  Future<void> _shareDocx() async {
    final m = _m!;
    final bytes = markdownToDocx(meetingMarkdown(m), title: displayTitle(m));
    await _shareFile('${_fileName(m)}.docx', bytes);
  }

  /// Shares the report as a PDF. Fonts may need downloading the first
  /// time, so this runs in the background with a note instead of a spinner.
  Future<void> _sharePdf() async {
    final m = _m!;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(t('pdf_making'))));
    final s = Settings.instance;
    try {
      final bytes = await reportPdf(
        meetingMarkdown(m),
        title: displayTitle(m),
        preferJapanese: s.outputLang == 'ja' || s.uiLang == 'ja',
      );
      messenger.hideCurrentSnackBar();
      await _shareFile('${_fileName(m)}.pdf', bytes);
    } catch (e) {
      debugPrint('pdf failed: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t('pdf_failed'))));
    }
  }

  /// Emails the minutes: a short text in the body and the full report
  /// attached. The attachment is made in the background, then the mail app
  /// opens; nothing waits behind a spinner.
  Future<void> _email() async {
    final m = _m!;
    final s = Settings.instance;
    final input = await showDialog<({String to, String attach})>(
      context: context,
      builder: (_) => _EmailDialog(
        initialTo: m.attendees.any((a) => a.email.contains('@'))
            ? [
                for (final a in m.attendees)
                  if (a.email.contains('@')) a.email,
              ].join(', ')
            : s.emailTo,
      ),
    );
    if (input == null || !mounted) return;
    final to = parseRecipients(input.to);
    if (m.attendees.isEmpty && input.to.trim() != s.emailTo) {
      s.set('emailTo', input.to.trim());
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(t('email_making'))));
    try {
      File? file;
      var mime = 'application/pdf';
      final md = meetingMarkdown(m);
      if (input.attach == 'pdf') {
        final bytes = await reportPdf(
          md,
          title: displayTitle(m),
          preferJapanese: s.outputLang == 'ja' || s.uiLang == 'ja',
        );
        file = await _tempFile('${_fileName(m)}.pdf', bytes);
      } else if (input.attach == 'docx') {
        mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        file = await _tempFile(
          '${_fileName(m)}.docx',
          markdownToDocx(md, title: displayTitle(m)),
        );
      }
      final r = await openEmail(
        to: to,
        subject: displayTitle(m),
        body: emailBody(m, attached: file != null),
        attachment: file,
        mime: mime,
      );
      messenger.hideCurrentSnackBar();
      if (r != 'sent') {
        messenger.showSnackBar(
          SnackBar(
            content: Text(t(r == 'manual' ? 'email_manual' : 'email_none')),
            duration: const Duration(seconds: 10),
          ),
        );
      }
    } catch (e) {
      debugPrint('email failed: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              t(input.attach == 'pdf' ? 'pdf_failed' : 'email_none'),
            ),
          ),
        );
    }
  }

  Future<File> _tempFile(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// Shares the dated action items as a calendar file.
  Future<void> _shareIcs() async {
    final m = _m!;
    final ics = actionItemsIcs(m);
    if (ics == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('ics_none'))));
      return;
    }
    await _shareFile('${_fileName(m)}.ics', utf8Bytes(ics));
  }

  Future<void> _shareFile(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], subject: displayTitle(_m!)),
    );
  }

  /// A file name from the meeting title, safe on every system.
  String _fileName(Meeting m) {
    final n = displayTitle(m)
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final short = n.length > 60 ? n.substring(0, 60).trim() : n;
    return short.isEmpty ? 'MeetNote' : short;
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) {
      return const Scaffold(
        body: Readable(child: Center(child: CircularProgressIndicator())),
      );
    }
    final running = Pipeline.instance.running[m.id];
    return CallbackShortcuts(
      bindings: {
        // Ctrl+Z on Windows takes back the latest edit.
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
      },
      child: Focus(
        autofocus: true,
        child: DefaultTabController(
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
                if (_history.canUndo)
                  IconButton(
                    tooltip: '${t('undo')}: ${_history.lastLabel}',
                    icon: const Icon(Icons.undo),
                    onPressed: _undo,
                  ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'share':
                        _share();
                      case 'share_docx':
                        _shareDocx();
                      case 'share_pdf':
                        _sharePdf();
                      case 'email':
                        _email();
                      case 'share_ics':
                        _shareIcs();
                      case 'chat_app':
                        _shareToChatApp();
                      case 'meeting_type':
                        _changeType();
                      case 'link_event':
                        _linkEvent();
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
                      value: 'share_docx',
                      enabled: m.analysis != null || m.segments.isNotEmpty,
                      child: Text(t('share_docx')),
                    ),
                    PopupMenuItem(
                      value: 'email',
                      enabled: m.analysis != null || m.segments.isNotEmpty,
                      child: Text(t('send_email')),
                    ),
                    PopupMenuItem(
                      value: 'share_pdf',
                      enabled: m.analysis != null || m.segments.isNotEmpty,
                      child: Text(t('share_pdf')),
                    ),
                    PopupMenuItem(
                      value: 'share_ics',
                      enabled: m.analysis != null,
                      child: Text(t('share_ics')),
                    ),
                    PopupMenuItem(
                      value: 'chat_app',
                      enabled: m.segments.isNotEmpty,
                      child: Text(t('chat_app')),
                    ),
                    PopupMenuItem(
                      value: 'meeting_type',
                      child: Text(
                        '${t('meeting_type')}: '
                        '${t('type_${m.meetingType ?? Settings.instance.meetingType}')}',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'link_event',
                      child: Text(t('link_event')),
                    ),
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
                    PopupMenuItem(
                      value: 'move',
                      child: Text(t('move_to_project')),
                    ),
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
            body: Readable(
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    if (_audioReady) _PlayerBar(player: _player),
                    if (running != null)
                      ListTile(
                        leading: const CircularProgressIndicator(),
                        title: Text(t('step_$running')),
                        // Nothing to wait for here: it goes on in the background.
                        subtitle: Text(t('processing_background')),
                      )
                    else if (m.status == MeetingStatus.error)
                      _ErrorBanner(
                        message: friendlyError(m.error),
                        onRetry: () => Pipeline.instance.process(
                          m.id,
                          transcribe: m.segments.isEmpty,
                        ),
                      )
                    else if (m.analysisStale && m.analysis != null)
                      Material(
                        color: Theme.of(context).colorScheme.secondaryContainer,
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
                          onPressed: () => _chooseModeAndRun(transcribe: true),
                          child: Text(t('process_now')),
                        ),
                      ),
                    if (m.micGaps.isNotEmpty)
                      _MicGapsBanner(gaps: m.micGaps, seek: _seek),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _SummaryTab(m: m, seek: _seek, open: _showLine),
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

/// What a report tab shows before it has content: a progress note while a
/// fast report is still writing this part, otherwise "no summary yet".
Widget _empty([Meeting? m]) {
  final writing = m != null && Pipeline.instance.running[m.id] == 'analyze';
  return Padding(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: writing
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Text(t('part_pending')),
              ],
            )
          : Text(t('not_analyzed')),
    ),
  );
}

/// One line with how long each processing step took, e.g.
/// "Transcribe 1:12 · Terms 0:31 · Summary 0:24 · Total 2:40".
class _TimingsLine extends StatelessWidget {
  const _TimingsLine(this.timings);
  final Map<String, int> timings;

  static const _order = [
    'transcribe',
    'voices',
    'terms',
    'overview',
    'summary',
    'logic',
    'timeline',
    'analysis',
    'total',
  ];

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final k in _order)
        if (timings[k] != null)
          '${t('time_$k')} ${fmtTime(timings[k]! / 1000)}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.timer_outlined, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${t('timings')}: ${parts.join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _bullets(Iterable<String> items) {
  final l = items.where((x) => x.isNotEmpty).toList();
  if (l.isEmpty) return Text(t('none'));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final x in l) Bullet(x)],
  );
}

/// A point of the report with the time it was said; tapping the time plays
/// it, tapping the quote shows the line in the transcript.
class _Point extends StatelessWidget {
  const _Point(this.x, {required this.seek, required this.open});
  final Object? x;
  final void Function(Object?) seek;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final e = x;
    if (e is! Map) return Bullet(pointText(e));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_s(e['time']).isEmpty)
            const Text('•  ')
          else
            TimeChip(_s(e['time']), onTap: () => seek(e['time'])),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(pointText(e)),
                // A decision changed later in the meeting, or only
                // provisional: said plainly, with what replaced it.
                if (e['status'] == 'changed' || e['status'] == 'tentative')
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        t('decision_${e['status']}'),
                        if (_s(e['note']).isNotEmpty) _s(e['note']),
                      ].join(': '),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                _Quote(e, open: open),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The big picture: what the meeting was for, how it went, where it ended
/// and its main conclusions, each with its source line.
extension on _SummaryTab {
  List<Widget> _overview(Map o) {
    Widget line(String key) => _s(o[key]).isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${t('overview_$key')}: ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: _s(o[key])),
                ],
              ),
            ),
          );
    return [
      SectionTitle(t('overview'), icon: Icons.map_outlined),
      line('goal'),
      line('flow'),
      line('outcome'),
      if (_list(o['conclusions']).isNotEmpty) ...[
        Text(
          t('overview_conclusions'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        _points(_list(o['conclusions']), this),
      ],
    ];
  }
}

Widget _points(Iterable<Object?> items, _SummaryTab tab) {
  final l = items.where((x) => pointText(x).isNotEmpty).toList();
  if (l.isEmpty) return Text(t('none'));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [for (final x in l) _Point(x, seek: tab.seek, open: tab.open)],
  );
}

class _SummaryTab extends StatelessWidget {
  const _SummaryTab({required this.m, required this.seek, required this.open});
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final a = m.analysis;
    if (a == null || !a.containsKey('summary')) {
      // Notes made while recording, until the report's summary arrives.
      if (m.liveChunks.isNotEmpty && Pipeline.instance.running[m.id] != null) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(t('part_pending'))),
              ],
            ),
            const SizedBox(height: 12),
            DraftSummary(chunks: m.liveChunks),
          ],
        );
      }
      return _empty(m);
    }
    final actions = _list(a['action_items']);
    final speakers = meetingSpeakers(m);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (m.analysisMode != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: const Icon(Icons.psychology, size: 18),
              label: Text(
                [
                  '${t('analysis_mode')}: ${t('mode_${m.analysisMode}')}',
                  if (m.llmProvider != null) providerLabel(m.llmProvider!),
                ].join(' · '),
              ),
            ),
          ),
        if (m.llmSkipped.isNotEmpty && m.llmProvider != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.swap_horiz, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t('llm_switched')
                        .replaceAll(
                          '{x}',
                          m.llmSkipped.map(providerLabel).join(', '),
                        )
                        .replaceAll('{p}', providerLabel(m.llmProvider!)),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        if (a['verification'] is Map) _VerificationLine(a['verification']),
        if (Pipeline.instance.running[m.id] == null) _TimingsLine(m.timings),
        if (a['overview'] is Map) ..._overview(a['overview'] as Map),
        SectionTitle(t('summary'), icon: Icons.notes),
        SelectableText(_s(a['summary'])),
        _Unseen(a['summary_unseen']),
        SectionTitle(t('key_points'), icon: Icons.star_outline),
        _points(_list(a['key_points']), this),
        SectionTitle(t('decisions'), icon: Icons.gavel),
        _points(_list(a['decisions']), this),
        SectionTitle(t('action_items'), icon: Icons.task_alt),
        if (actions.isEmpty) Text(t('none')),
        for (final e in actions)
          Card(
            child: ListTile(
              leading: switch (speakerFor(speakers, _s((e as Map)['owner']))) {
                final who? => SpeakerAvatar(who, size: 30),
                null => const Icon(Icons.check_box_outline_blank),
              },
              title: SelectableText(_s(e['task'])),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (_s(e['owner']).isNotEmpty)
                        '${t('owner')}: ${_s(e['owner'])}',
                      if (_s(e['due']).isNotEmpty)
                        '${t('due')}: ${_s(e['due'])}',
                    ].join(' · '),
                  ),
                  _Quote(e, open: open),
                ],
              ),
              trailing: _s(e['time']).isEmpty
                  ? null
                  : IconButton(
                      tooltip: _s(e['time']),
                      icon: const Icon(Icons.play_circle_outline),
                      onPressed: () => seek(e['time']),
                    ),
            ),
          ),
        SectionTitle(t('recommendations'), icon: Icons.lightbulb_outline),
        if (!a.containsKey('recommendations') &&
            Pipeline.instance.running[m.id] == 'analyze')
          Text(t('part_pending'))
        else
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
        const Center(child: Watermark()),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _LogicTab extends StatelessWidget {
  const _LogicTab({
    required this.m,
    required this.seek,
    required this.open,
    required this.feedback,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final void Function(Object?) open;
  final void Function(String) feedback;

  @override
  Widget build(BuildContext context) {
    final logic = m.analysis?['logic'];
    if (logic is! Map) return _empty(m);
    final speakers = meetingSpeakers(m);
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
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SpeakerTag(
                            speakers: speakers,
                            text: _s(e['speaker']),
                          ),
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
                  _Quote(e, open: open),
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
            subtitle: _Quote(e, open: open),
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
                children: [
                  _Quote(e, open: open),
                  SelectableText(_s(e['explanation'])),
                ],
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
  const _Quote(this.e, {required this.open});
  final Map e;
  final void Function(Object?) open;

  @override
  Widget build(BuildContext context) {
    final quote = _s(e['quote']);
    final unverified = e['verified'] == false;
    final unseen = _list(e['unseen']);
    if (quote.isEmpty && !unverified && unseen.isEmpty) {
      return const SizedBox.shrink();
    }
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quote.isNotEmpty)
            InkWell(
              onTap: e['seg'] == null ? null : () => open(e['seg']),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '“$quote”',
                      style: const TextStyle(fontStyle: FontStyle.italic),
                    ),
                    if (e['seg'] != null)
                      TextSpan(
                        text: '  #${e['seg']} ›',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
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
          _Unseen(unseen),
        ],
      ),
    );
  }
}

/// Numbers in the report that nobody said in the meeting.
class _Unseen extends StatelessWidget {
  const _Unseen(this.numbers);
  final Object? numbers;

  @override
  Widget build(BuildContext context) {
    final l = _list(numbers);
    if (l.isEmpty) return const SizedBox.shrink();
    final color = Colors.orange.shade800;
    return Tooltip(
      message: t('unseen_hint'),
      triggerMode: TooltipTriggerMode.tap,
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.pin_outlined, size: 16, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${t('unseen_numbers')}: ${l.join(', ')}',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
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
        Expanded(
          child: Text(
            '${t('verified_count')}: $ok/$checked'
            '${(v['unseen'] as num? ?? 0) > 0 ? ' · ${t('unseen_count').replaceAll('{n}', '${v['unseen']}')}' : ''}',
          ),
        ),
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
    if (items.isEmpty) return _empty(m);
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
    required this.renameSpeakers,
    required this.changeSpeaker,
    required this.delete,
    required this.merge,
    required this.split,
  });
  final Meeting m;
  final void Function(Object?) seek;
  final VoidCallback renameSpeakers;
  final void Function(int) changeSpeaker;
  final void Function(int) edit;
  final void Function(Doubt) dismiss;
  final void Function(int) delete;
  final void Function(int) merge;
  final void Function(int) split;

  @override
  State<_TranscriptTab> createState() => _TranscriptTabState();
}

class _TranscriptTabState extends State<_TranscriptTab> {
  /// Show only the lines worth a second listen.
  bool _onlyDoubts = false;

  /// Speaker labels to show; empty shows everyone.
  final Set<String> _only = {};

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

  /// Play, edit, look up or rename, from a long press on a line.
  Future<void> _lineActions(int i, SpeakerInfo who) async {
    final s = widget.m.segments[i];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: SpeakerAvatar(who),
                title: Text(who.display),
                subtitle: Text('#${i + 1} · ${fmtTime(s.start)}'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.play_arrow),
                title: Text(t('play_from_here')),
                onTap: () {
                  Navigator.pop(c);
                  widget.seek(s.start);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(t('edit_segment')),
                onTap: () {
                  Navigator.pop(c);
                  widget.edit(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.call_split),
                title: Text(t('split_line')),
                onTap: () {
                  Navigator.pop(c);
                  widget.split(i);
                },
              ),
              if (i + 1 < widget.m.segments.length)
                ListTile(
                  leading: const Icon(Icons.merge),
                  title: Text(t('merge_next')),
                  onTap: () {
                    Navigator.pop(c);
                    widget.merge(i);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(t('delete_line')),
                onTap: () {
                  Navigator.pop(c);
                  widget.delete(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.translate),
                title: Text(t('dict_lookup')),
                onTap: () {
                  Navigator.pop(c);
                  showWordsInText(context, s.text);
                },
              ),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(t('change_speaker')),
                onTap: () {
                  Navigator.pop(c);
                  widget.changeSpeaker(i);
                },
              ),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: Text(t('rename_speakers')),
                onTap: () {
                  Navigator.pop(c);
                  widget.renameSpeakers();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    if (m.segments.isEmpty) return _empty();
    final speakers = meetingSpeakers(m);
    final byLabel = {for (final s in speakers) s.label: s};
    final byLine = <int, List<Doubt>>{};
    for (final d in m.doubts) {
      byLine.putIfAbsent(d.line, () => []).add(d);
    }
    final lines = [
      for (var i = 0; i < m.segments.length; i++)
        if ((!_onlyDoubts || byLine.containsKey(i)) &&
            (_only.isEmpty || _only.contains(m.segments[i].speaker)))
          i,
    ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w400,
    );
    // With the keyboard open the tab can get very short: the panel and
    // banners then scroll on their own instead of overflowing the screen.
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * .6),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _SpeakerPanel(
                    speakers: speakers,
                    selected: _only,
                    onToggle: (l) => setState(
                      () => _only.contains(l) ? _only.remove(l) : _only.add(l),
                    ),
                    onRename: widget.renameSpeakers,
                  ),
                  if (byLine.isNotEmpty)
                    Material(
                      color: scheme.tertiaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
                        child: Row(
                          children: [
                            Icon(
                              Icons.hearing,
                              size: 18,
                              color: scheme.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t('doubt_count')
                                    .replaceAll('{n}', '${byLine.length}'),
                                style: TextStyle(
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                            ),
                            FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(t('doubt_only')),
                              selected: _onlyDoubts,
                              onSelected: (v) =>
                                  setState(() => _onlyDoubts = v),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 24),
              itemCount: lines.length + 1,
              itemBuilder: (_, k) {
                if (k == lines.length) {
                  return Column(
                    children: [
                      TranscriptFeedback(m: m),
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Center(child: Watermark()),
                      ),
                    ],
                  );
                }
                final i = lines[k];
                final s = m.segments[i];
                final who = byLabel[s.speaker]!;
                final color = who.color(context);
                // A new block starts when the speaker changes or lines were
                // skipped by a filter; the name is shown once per block.
                final first =
                    k == 0 ||
                    m.segments[lines[k - 1]].speaker != s.speaker ||
                    lines[k - 1] != i - 1;
                final doubts = byLine[i] ?? const <Doubt>[];
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => widget.seek(s.start),
                  onLongPress: () => _lineActions(i, who),
                  child: Padding(
                    padding: EdgeInsets.only(top: first ? 10 : 0, bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Gutter: avatar at the start of a block, time after.
                        SizedBox(
                          width: 44,
                          child: first
                              ? Padding(
                                  padding: const EdgeInsets.only(
                                    left: 4,
                                    top: 2,
                                  ),
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: SpeakerAvatar(who, size: 30),
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    fmtTime(s.start),
                                    textAlign: TextAlign.center,
                                    style: muted?.copyWith(fontSize: 10),
                                  ),
                                ),
                        ),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: doubts.isEmpty
                                      ? color.withValues(alpha: .35)
                                      : scheme.tertiary,
                                  width: doubts.isEmpty ? 2 : 3,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(10, 2, 0, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (first)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: who.display,
                                            style: TextStyle(
                                              color: color,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          TextSpan(
                                            text:
                                                '   ${fmtTime(s.start)} · #${i + 1}',
                                            style: muted,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                Text(s.text, style: theme.textTheme.bodyMedium),
                                if (s.original != null)
                                  Text(
                                    '${t('original_text')}: ${s.original}',
                                    style: theme.textTheme.bodySmall?.copyWith(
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
                                            visualDensity:
                                                VisualDensity.compact,
                                            avatar: Icon(
                                              d.kind == 'unsure'
                                                  ? Icons.hearing
                                                  : Icons.help_outline,
                                              size: 16,
                                            ),
                                            label: Text(
                                              _doubtLabel(d),
                                              style: theme.textTheme.bodySmall,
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
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Who spoke and for how long: a share bar and one chip per speaker.
/// Tapping a chip shows only that speaker's lines.
class _SpeakerPanel extends StatelessWidget {
  const _SpeakerPanel({
    required this.speakers,
    required this.selected,
    required this.onToggle,
    required this.onRename,
  });
  final List<SpeakerInfo> speakers;
  final Set<String> selected;
  final void Function(String) onToggle;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final total = speakers.fold<double>(0, (a, s) => a + s.seconds);
    final scheme = Theme.of(context).colorScheme;
    final guessed = speakers.any((s) => s.name == null && s.guess != null);
    return Material(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (total > 0)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 6,
                    child: Row(
                      children: [
                        for (final s in speakers)
                          if (s.seconds > 0)
                            Expanded(
                              flex: (s.seconds * 10).round().clamp(1, 1 << 30),
                              child: Container(
                                color: s
                                    .color(context)
                                    .withValues(
                                      alpha:
                                          selected.isEmpty ||
                                              selected.contains(s.label)
                                          ? 1
                                          : .25,
                                    ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final s in speakers)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              visualDensity: VisualDensity.compact,
                              showCheckmark: false,
                              selected: selected.contains(s.label),
                              avatar: SpeakerAvatar(s, size: 22),
                              labelPadding: const EdgeInsets.only(
                                left: 2,
                                right: 4,
                              ),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    total > 0
                                        ? '${s.display}  ${(s.seconds * 100 / total).round()}%'
                                        : s.display,
                                  ),
                                  if (s.source == 'voice') ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.graphic_eq,
                                      size: 14,
                                      color: s.color(context),
                                    ),
                                  ],
                                ],
                              ),
                              onSelected: (_) => onToggle(s.label),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('rename_speakers'),
                  visualDensity: VisualDensity.compact,
                  icon: Badge(
                    isLabelVisible: guessed,
                    smallSize: 8,
                    child: const Icon(Icons.badge_outlined),
                  ),
                  onPressed: onRename,
                ),
              ],
            ),
            if (guessed)
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 8),
                child: Text(
                  t('speaker_guess_banner'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tells the user which parts of the meeting were not recorded because the
/// microphone was taken away, e.g. by a phone call.
class _MicGapsBanner extends StatelessWidget {
  const _MicGapsBanner({required this.gaps, required this.seek});
  final List<MicGap> gaps;
  final Future<void> Function(Object?) seek;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.mic_off, size: 18, color: scheme.onErrorContainer),
          Text(
            t('mic_gaps_title'),
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          for (final g in gaps)
            ActionChip(
              visualDensity: VisualDensity.compact,
              label: Text(
                '${fmtTime(g.start)}–${fmtTime(g.end)} · ${t('gap_${g.reason}')}',
              ),
              onPressed: () => seek(g.start),
            ),
        ],
      ),
    );
  }
}

/// Asks whom to email the minutes to and what to attach.
class _EmailDialog extends StatefulWidget {
  const _EmailDialog({required this.initialTo});
  final String initialTo;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  late final _to = TextEditingController(text: widget.initialTo);
  var _attach = 'pdf';

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('send_email')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _to,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          maxLines: null,
          decoration: InputDecoration(
            labelText: t('email_to'),
            hintText: t('email_to_hint'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Text(t('email_attach'), style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [
            for (final k in const ['pdf', 'docx', 'none'])
              ButtonSegment(value: k, label: Text(t('attach_$k'))),
          ],
          selected: {_attach},
          onSelectionChanged: (v) => setState(() => _attach = v.first),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (to: _to.text, attach: _attach)),
        child: Text(t('send')),
      ),
    ],
  );
}
