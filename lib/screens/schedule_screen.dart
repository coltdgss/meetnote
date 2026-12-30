/// Getting a meeting ready ahead of time (chuẩn bị trước cuộc họp), on one
/// page: its name, documents, time, goal and people. How to record it comes
/// folded underneath: spoken language, sound source, summary template,
/// report language and project, all chosen once. The language pack it needs is
/// fetched in the background, and at meeting time the home screen shows a
/// Start button that records with these choices, no questions.
library;

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../main.dart' show messengerKey;
import '../models.dart';
import '../platform.dart';
import '../projects.dart';
import '../services/calendar.dart';
import '../services/local_speech.dart';
import '../services/meeting_alarms.dart';
import '../services/prep_store.dart';
import '../services/system_audio.dart';
import '../services/upcoming.dart';
import '../settings.dart';
import '../storage.dart';
import 'lang_board.dart';
import 'meeting_type_picker.dart';
import 'prep_docs.dart';
import 'prep_screen.dart';
import 'projects_ui.dart';
import 'ready_tips.dart';
import 'record_setup.dart';
import 'upcoming_card.dart';
import 'widgets.dart' show BottomActions, Readable, confirmAction;

/// Opens the preparation of a meeting ahead of time: [initial] to change
/// one, or a new one, on [day] or from a calendar [event]. [prepare] names the
/// page after the preparation rather than the time. Returns the saved
/// preparation, or null.
Future<MeetingPrep?> showScheduleMeeting(
  BuildContext context, {
  MeetingPrep? initial,
  DateTime? day,
  CalendarEvent? event,
  bool prepare = false,
}) => Navigator.of(context).push<MeetingPrep>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ScheduleScreen(
      initial: initial,
      day: day,
      event: event,
      prepare: prepare,
    ),
  ),
);

/// The next round half hour at least 15 minutes from [now].
DateTime nextSlot(DateTime now) {
  final t = now.add(const Duration(minutes: 15));
  final half = t.minute < 30 ? 30 : 60;
  return DateTime(t.year, t.month, t.day, t.hour).add(Duration(minutes: half));
}

/// [nextSlot], or on a later [day] at the usual start of work.
DateTime slotOn(DateTime? day, DateTime now) {
  if (day == null) return nextSlot(now);
  final at = DateTime(day.year, day.month, day.day, 9);
  final today = DateTime(now.year, now.month, now.day);
  return DateTime(day.year, day.month, day.day).isAfter(today)
      ? at
      : nextSlot(now);
}

/// "10 phút trước", "Đúng giờ họp", "Không nhắc".
String remindLabel(int minutes) => switch (minutes) {
  < 0 => t('alarm_none'),
  0 => t('alarm_at_start'),
  1440 => t('alarm_day'),
  60 => t('alarm_hour'),
  _ => t('alarm_minutes').replaceAll('{n}', '$minutes'),
};

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({
    super.key,
    this.initial,
    this.day,
    this.event,
    this.prepare = false,
  });
  final MeetingPrep? initial;
  final DateTime? day;
  final CalendarEvent? event;
  final bool prepare;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  late MeetingPrep _p;
  final _name = TextEditingController();
  final _goal = TextEditingController();
  final _people = TextEditingController();

  /// The page as it was opened, to tell whether anything was typed.
  late String _start;
  bool _systemOk = false;
  List<Meeting> _meetings = [];
  List<PastRoster> _rosters = [];
  bool _saving = false;

  /// Whether the phone may show the reminder to the minute.
  bool _exact = true;
  late final AppLifecycleListener _life;

  /// Choices changed by hand; a calendar event must not overwrite them.
  final _touched = <String>{};

  bool get _isNew => widget.initial == null;

  /// Both, unless one source was picked for this meeting.
  SoundSource get _source =>
      _p.source.isEmpty ? SoundSource.both : SoundSource.parse(_p.source);

  @override
  void initState() {
    super.initState();
    _p =
        widget.initial?.copy() ??
        MeetingPrep(startAt: slotOn(widget.day, DateTime.now()));
    _name.text = _p.name;
    if (!_isNew) {
      _touched.addAll(['lang', 'out', 'type', 'project']);
    }
    _show();
    if (widget.event case final e?) _useEvent(e);
    _start = _snapshot();
    unawaited(_load());
    unawaited(_checkExact());
    // Back from Android's settings, where the user may have allowed it.
    _life = AppLifecycleListener(onResume: _checkExact);
  }

  /// Fills the text boxes from the preparation.
  void _show() {
    _goal.text = _p.goal;
    _people.text = rosterText(_p.parties);
  }

  /// Takes the goal and people typed into the preparation.
  void _take() {
    _p.goal = _goal.text.trim();
    // Untouched, the list keeps what the box does not show.
    if (_people.text.trim() != rosterText(_p.parties)) {
      _p.parties = retypeRoster(_p.parties, _people.text);
    }
  }

  /// What the user fills in; choices the app suggests are left out.
  String _snapshot() {
    _take();
    return jsonEncode([
      _name.text.trim(),
      _p.startAt?.toIso8601String(),
      _p.minutes,
      _p.remind,
      _p.contentOnly().toJson(),
      _touched.toList(),
      _p.source,
    ]);
  }

  /// Closes with Back: asks first when something was filled in.
  Future<void> _close() async {
    if (_saving) return;
    if (_snapshot() != _start) {
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('prep_unsaved')),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(c).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(c, 'discard'),
              child: Text(t('prep_discard')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('prep_keep_editing')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'save'),
              child: Text(t('save')),
            ),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'save') return _save();
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _checkExact() async {
    final ok = await MeetingAlarms.instance.exact();
    if (mounted) setState(() => _exact = ok);
  }

  Future<void> _load() async {
    await ProjectStore.instance.load();
    final preps = await PrepStore.instance.load();
    try {
      _systemOk = await SystemAudio.instance.supported();
    } catch (_) {}
    try {
      _meetings = await MeetingStore.instance.list();
    } catch (e) {
      debugPrint('meetings unreadable for preparation: $e');
    }
    try {
      await LocalPacks.instance.refresh();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _rosters = pastRosters(
        _meetings,
        preps.where((x) => x.id != _p.id),
        unnamedParty: t('roster_invited'),
      );
      _suggest();
    });
  }

  /// Fills what the user has not chosen from habits (and the calendar
  /// event, when the meeting came from one).
  void _suggest() {
    final s = suggestFor(
      _meetings,
      calendarEvent: _p.calendarEvent.isEmpty ? null : _p.calendarEvent,
    ).toSetup(source: startSource(_systemOk));
    if (!_touched.contains('lang') || _p.meetingLang.isEmpty) {
      _p.meetingLang = s.meetingLang;
    }
    if (!_touched.contains('out') || _p.outputLang.isEmpty) {
      _p.outputLang = s.outputLang;
    }
    if (!_touched.contains('type') || _p.meetingType.isEmpty) {
      _p.meetingType = s.meetingType;
    }
    if (!_touched.contains('project') && s.projectId != null) {
      _p.projectId = s.projectId!;
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _name.dispose();
    _goal.dispose();
    _people.dispose();
    super.dispose();
  }

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final start = _p.startAt ?? nextSlot(now);
    final day = await showDatePicker(
      context: context,
      initialDate: start.isBefore(now) ? now : start,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (time == null || !mounted) return;
    setState(() {
      _p.startAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
      _p.usedAt = null;
    });
  }

  /// Takes name, time, place and invited people from a calendar event.
  Future<void> _fromCalendar() async {
    final cal = CalendarService.instance;
    try {
      if (!await cal.ready()) {
        if (!await cal.connect()) return;
        await Settings.instance.setBool('calendarLink', true);
      }
      final now = DateTime.now();
      final events = [
        for (final e in await cal.events(
          now.subtract(const Duration(hours: 1)),
          now.add(const Duration(days: 14)),
        ))
          if (!e.allDay && e.title.isNotEmpty && e.end.isAfter(now)) e,
      ];
      if (!mounted) return;
      if (events.isEmpty) {
        messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(t('sched_no_events'))),
        );
        return;
      }
      final e = await showDialog<CalendarEvent>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(t('sched_from_calendar')),
          children: [
            for (final e in events)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, e),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text(e.title),
                  subtitle: Text(
                    [
                      whenLabel(e.start, now),
                      if (e.attendees.isNotEmpty)
                        t('roster_people')
                            .replaceAll('{n}', '${e.attendees.length}'),
                    ].join(' · '),
                  ),
                ),
              ),
          ],
        ),
      );
      if (e == null || !mounted) return;
      setState(() => _useEvent(e));
    } catch (err) {
      debugPrint('calendar for preparation failed: $err');
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(t('sched_calendar_failed'))),
      );
    }
  }

  void _useEvent(CalendarEvent e) {
    _take();
    _name.text = e.title;
    _p
      ..calendarEvent = e.title
      ..startAt = e.start
      ..minutes = e.end.difference(e.start).inMinutes.clamp(0, 24 * 60)
      ..usedAt = null;
    if (e.location.isNotEmpty && _p.location.trim().isEmpty) {
      _p.location = e.location;
    }
    final invited = [
      for (final a in e.attendees)
        if (a.label.isNotEmpty) PrepPerson(name: a.label),
    ];
    if (invited.isNotEmpty) {
      final have = {for (final x in _p.people) x.name.trim().toLowerCase()};
      final add = [
        for (final x in invited)
          if (!have.contains(x.name.trim().toLowerCase())) x,
      ];
      if (add.isNotEmpty) {
        _p.parties.add(PrepParty(name: t('roster_invited'), people: add));
      }
    }
    _show();
    _suggest();
  }

  void _addRoster(PastRoster r) {
    setState(() {
      _take();
      for (final src in r.parties) {
        final key = src.name.trim().toLowerCase();
        var dst = key.isEmpty
            ? null
            : _p.parties
                  .where((x) => x.name.trim().toLowerCase() == key)
                  .firstOrNull;
        if (dst == null) {
          dst = PrepParty(name: src.name, side: src.side);
          _p.parties.add(dst);
        }
        for (final person in src.people) {
          final n = person.name.trim().toLowerCase();
          if (n.isEmpty ||
              dst.people.any((x) => x.name.trim().toLowerCase() == n)) {
            continue;
          }
          dst.people.add(person.copy());
        }
      }
      _show();
    });
  }

  /// The full preparation (people, agenda, materials), keeping this
  /// screen's schedule and choices.
  Future<void> _openContent() async {
    _take();
    final edited = await showMeetingPrep(
      context,
      _p.copy()..name = _name.text.trim(),
    );
    if (edited == null || !mounted) return;
    setState(() {
      final keep = _p;
      _p = edited
        ..id = keep.id
        ..startAt = keep.startAt
        ..minutes = keep.minutes
        ..remind = keep.remind
        ..meetingLang = keep.meetingLang
        ..outputLang = keep.outputLang
        ..meetingType = keep.meetingType
        ..source = keep.source
        ..projectId = keep.projectId
        ..calendarEvent = keep.calendarEvent
        ..usedAt = keep.usedAt;
      if (_name.text.trim().isEmpty) _name.text = edited.name;
      _show();
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    _take();
    final p = _p.copy()..name = _name.text.trim();
    if (p.name.isEmpty) {
      p.name = p.startAt == null
          ? t('prep_title')
          : '${t('meetings')} ${whenLabel(p.startAt!)}';
    }
    final MeetingPrep saved;
    try {
      saved = await PrepStore.instance.save(p);
    } catch (_) {
      // Not saved: the page stays open and can be saved again.
      _saving = false;
      rethrow;
    }
    // The pack it needs comes now on Wi-Fi, or once on Wi-Fi.
    if (saved.meetingLang.isNotEmpty) {
      unawaited(prefetchPackFor(saved.meetingLang));
    }
    // Without this permission Android shows no reminder at all.
    final silent =
        saved.scheduled &&
        saved.remind >= 0 &&
        !await MeetingAlarms.instance.allowed();
    if (!mounted) return;
    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          !saved.scheduled
              ? t('prep_saved')
              : silent
              ? t(isAndroid ? 'alarm_blocked' : 'alarm_blocked_pc')
              : saved.remind < 0
              ? t('sched_saved')
              : t('alarm_saved')
                    .replaceAll('{when}', remindLabel(saved.remind)),
        ),
      ),
    );
    // A date or time box opened while saving closes with the page.
    final page = ModalRoute.of(context);
    Navigator.of(context)
      ..popUntil((r) => r == page || r.isFirst)
      ..pop(saved);
  }

  Future<void> _delete() async {
    if (!await confirmAction(
      context,
      t('sched_delete_confirm'),
      action: t('delete'),
      destructive: true,
    )) {
      return;
    }
    await PrepStore.instance.delete(_p.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tree = ProjectStore.instance.tree;
    final pack = packLine(_p);
    final missing = _p.meetingLang.isEmpty
        ? null
        : missingPackFor(_p.meetingLang);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            t(
              widget.prepare
                  ? 'prep_title'
                  : _isNew
                  ? 'cal_add'
                  : 'sched_title',
            ),
          ),
          actions: [
            if (!_isNew && _p.id.isNotEmpty)
              IconButton(
                tooltip: t('delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete,
              ),
          ],
        ),
        body: Readable(
          child: ListenableBuilder(
            listenable: LocalPacks.instance,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                const SizedBox(height: 4),
                TextField(
                  key: const ValueKey('sched_name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: t('sched_name'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(t('sched_from_calendar')),
                    onPressed: _fromCalendar,
                  ),
                ),
                _Heading(Icons.description_outlined, t('doc_section')),
                PrepDocsBox(docs: _p.docs, onChanged: () => setState(() {})),
                const SizedBox(height: 8),
                // When.
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: Text(t('sched_when')),
                  subtitle: Text(
                    _p.startAt == null
                        ? t('sched_no_time')
                        : whenLabel(_p.startAt!),
                    style: TextStyle(color: scheme.onSurface),
                  ),
                  trailing: _p.startAt == null
                      ? const Icon(Icons.chevron_right)
                      : IconButton(
                          tooltip: t('sched_no_time'),
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _p.startAt = null),
                        ),
                  onTap: _pickWhen,
                ),
                if (_p.startAt != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 40, bottom: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final m in const [30, 45, 60, 90, 120])
                          ChoiceChip(
                            label: Text(
                              t('sched_minutes').replaceAll('{n}', '$m'),
                            ),
                            selected: (_p.minutes == 0 ? 60 : _p.minutes) == m,
                            onSelected: (_) => setState(() => _p.minutes = m),
                          ),
                      ],
                    ),
                  ),
                if (_p.startAt != null)
                  _Choice(
                    key: const ValueKey('sched_remind'),
                    icon: _p.remind < 0
                        ? Icons.notifications_off_outlined
                        : Icons.notifications_active_outlined,
                    label: t('alarm_label'),
                    value: remindLabel(_p.remind),
                    onTap: () async {
                      final v = await pickChoice(context, t('alarm_label'), {
                        for (final m in const [0, 5, 10, 15, 30, 60, 1440, -1])
                          '$m': remindLabel(m),
                      }, '${_p.remind}');
                      if (v == null || !mounted) return;
                      setState(() => _p.remind = int.parse(v));
                    },
                  ),
                if (_p.startAt != null && _p.remind >= 0 && !_exact)
                  Padding(
                    padding: const EdgeInsets.only(left: 40, bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t('alarm_inexact'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        TextButton(
                          onPressed: MeetingAlarms.instance.askExact,
                          child: Text(t('alarm_allow')),
                        ),
                      ],
                    ),
                  ),
                if (_p.startAt != null && isDesktop)
                  Padding(
                    padding: const EdgeInsets.only(left: 40, bottom: 4),
                    child: Text(
                      t('alarm_desktop'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 8),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('sched_goal'),
                  controller: _goal,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: t('prep_goal'),
                    hintText: t('prep_goal_hint'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('sched_people'),
                  controller: _people,
                  minLines: 2,
                  maxLines: 10,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: t('attendees'),
                    hintText: t('sched_people_hint'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (_rosters.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: RosterPicker(
                      rosters: _rosters,
                      onPicked: _addRoster,
                    ),
                  ),
                const SizedBox(height: 12),
                Card.outlined(
                  child: ListTile(
                    leading: Icon(
                      Icons.fact_check_outlined,
                      color: scheme.primary,
                    ),
                    title: Text(t('sched_content')),
                    subtitle: Text(
                      prepSummary(
                        _p,
                        empty: t('sched_content_hint'),
                        withName: false,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openContent,
                  ),
                ),
                ExpansionTile(
                  key: const ValueKey('sched_recording'),
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(),
                  leading: const Icon(Icons.tune),
                  title: Text(t('sched_recording')),
                  subtitle: Text(
                    [
                      if (_p.meetingLang.isNotEmpty)
                        meetingLangName(_p.meetingLang),
                      if (_p.meetingType.isNotEmpty)
                        t('type_${_p.meetingType}'),
                      if (_p.outputLang.isNotEmpty)
                        '${t('output_lang')}: ${reportLangName(_p.outputLang)}',
                    ].join(' · '),
                  ),
                  children: [
                    _Choice(
                      icon: Icons.record_voice_over_outlined,
                      label: t('meeting_lang'),
                      value: meetingLangName(_p.meetingLang),
                      onTap: () async {
                        final v = await pickMeetingLang(
                          context,
                          t('meeting_lang'),
                          _p.meetingLang.isEmpty ? 'auto' : _p.meetingLang,
                        );
                        if (v == null || !mounted) return;
                        setState(() {
                          _touched.add('lang');
                          _p.meetingLang = v;
                        });
                      },
                    ),
                    if (pack.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 40, bottom: 4),
                        child: Row(
                          children: [
                            Icon(
                              missing == null
                                  ? Icons.offline_pin_outlined
                                  : Icons.downloading,
                              size: 18,
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                pack,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            if (missing != null &&
                                !LocalPacks.instance.downloading.containsKey(
                                  missing.id,
                                ))
                              TextButton(
                                onPressed: () =>
                                    guidedPackDownload(context, missing),
                                child: Text(t('download')),
                              ),
                          ],
                        ),
                      ),
                    if (_systemOk)
                      _Choice(
                        icon: Icons.graphic_eq,
                        label: t('sound_source'),
                        value: t('source_${_source.name}'),
                        onTap: () async {
                          final v = await pickChoice(
                            context,
                            t('sound_source'),
                            {
                              for (final x in SoundSource.values)
                                x.name: t('source_${x.name}'),
                            },
                            _source.name,
                          );
                          if (v == null || !mounted) return;
                          // Both is what every recording starts with.
                          setState(
                            () =>
                                _p.source = v == SoundSource.both.name ? '' : v,
                          );
                        },
                      ),
                    _Choice(
                      icon: Icons.article_outlined,
                      label: t('meeting_type'),
                      value: _p.meetingType.isEmpty
                          ? '—'
                          : t('type_${_p.meetingType}'),
                      onTap: () async {
                        final v = await pickMeetingType(
                          context,
                          _p.meetingType,
                        );
                        if (v == null || !mounted) return;
                        setState(() {
                          _touched.add('type');
                          _p.meetingType = v;
                        });
                      },
                    ),
                    _Choice(
                      icon: Icons.translate,
                      label: t('output_lang'),
                      value: reportLangName(_p.outputLang),
                      onTap: () async {
                        final v = await pickReportLang(context, _p.outputLang);
                        if (v == null || !mounted) return;
                        setState(() {
                          _touched.add('out');
                          _p.outputLang = v;
                        });
                      },
                    ),
                    if (tree.projects.values.any((p) => !p.deleted))
                      _Choice(
                        icon: Icons.folder_outlined,
                        label: t('projects'),
                        value: _p.projectId.isEmpty
                            ? t('project_none')
                            : tree.pathLabel(_p.projectId),
                        onTap: () async {
                          final v = await pickProject(
                            context,
                            title: t('projects'),
                            selected: _p.projectId.isEmpty
                                ? null
                                : _p.projectId,
                            noneLabel: t('project_none'),
                          );
                          if (v == null || !mounted) return;
                          setState(() {
                            _touched.add('project');
                            _p.projectId = v.id ?? '';
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: BottomActions(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              key: const ValueKey('sched_save'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              icon: const Icon(Icons.check),
              label: Text(t('save')),
              onPressed: _save,
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.titleSmall)),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(
      value,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}
