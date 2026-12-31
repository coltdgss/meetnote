import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../models.dart';
import '../platform.dart';
import '../projects.dart';
import '../services/calendar.dart';
import '../services/live_stt.dart';
import '../services/local_speech.dart';
import '../services/prep_store.dart';
import '../services/project_memory.dart';
import '../services/prompts.dart';
import '../services/record_habits.dart';
import '../services/record_presets.dart';
import '../services/upcoming.dart';
import '../services/system_audio.dart';
import '../settings.dart';
import 'lang_board.dart';
import 'language_packs_screen.dart';
import 'meeting_lang_picker.dart';
import 'meeting_type_picker.dart';
import 'mic_picker.dart';
import 'prep_docs.dart';
import 'prep_screen.dart';
import 'preset_cards.dart';
import 'ready_tips.dart';
import 'memory_card.dart';
import 'projects_ui.dart';
import 'settings_screen.dart';
import 'translate_ui.dart';
import 'widgets.dart' show DragRow, fmtClock;

export 'meeting_lang_picker.dart'
    show meetingLangName, meetingLangOptions, pickMeetingLang;

/// Suggestions for a recording starting now, from [meetings] already
/// recorded. [calendarEvent] is the event going on now, if known.
RecordSuggestion suggestFor(List<Meeting> meetings, {String? calendarEvent}) {
  final s = Settings.instance;
  final tree = ProjectStore.instance.tree;
  return suggestRecordSetup(
    now: DateTime.now(),
    history: [
      for (final m in meetings)
        if (m.status != MeetingStatus.recording)
          PastRecording.of(m, projectId: tree.projectOf(m.id)),
    ],
    defaults: RecordDefaults(
      meetingType: s.meetingType,
      meetingLang: s.meetingLang,
      outputLang: s.outputLang,
      projectId: ProjectStore.instance.current,
      typeAt: s.pickedAt('meetingType'),
      langAt: s.pickedAt('meetingLang'),
      outAt: s.pickedAt('outputLang'),
    ),
    calendarEvent: calendarEvent,
    meetingTypes: meetingTypes.toSet(),
    meetingLangs: {
      ...meetingLangOptions().keys,
      // Mixes used before stay valid suggestions.
      for (final m in meetings)
        if (isMixLang(m.meetingLang)) m.meetingLang!,
    },
    outputLangs: {
      ...languageCodes,
      'meeting',
      'both',
      // Bilingual reports used before stay valid suggestions.
      for (final m in meetings)
        if (reportLangs(m.outputLang).length > 1) m.outputLang!,
    },
    projects: {
      for (final p in tree.projects.values)
        if (!p.deleted) p.id,
    },
  );
}

/// [setup] with [prep], or else the meeting prepared for now if there is
/// one (see duePrep): its choices win over habits. Returns the
/// preparation used.
MeetingPrep? applyDuePrep(
  RecordSetup setup, {
  bool systemOk = true,
  MeetingPrep? prep,
}) {
  final p = prep ?? duePrep(PrepStore.instance.preps, DateTime.now());
  if (p == null) return null;
  applyPrep(
    setup,
    p,
    sources: soundSources(systemOk),
    projects: {
      for (final x in ProjectStore.instance.tree.projects.values)
        if (!x.deleted) x.id,
    },
  );
  return p;
}

/// Projects a meeting can be filed into.
Set<String> openProjects() => {
  for (final p in ProjectStore.instance.tree.projects.values)
    if (!p.deleted) p.id,
};

/// Fills [setup] with the saved set used last, and returns it. The project
/// open on the home screen and the quick language switch ([quickLang]) win.
RecordPreset? applyLastPreset(RecordSetup setup, {String? quickLang}) {
  final s = Settings.instance;
  final p = s.presets.where((x) => x.id == s.lastPreset).firstOrNull;
  if (p == null) return null;
  p.applyTo(setup, projects: openProjects());
  if (ProjectStore.instance.current case final open?) setup.projectId = open;
  if (quickLang != null) setup.meetingLang = quickLang;
  return p;
}

/// Asks how to record before starting, with every choice already filled in
/// from the user's habits, so one tap on Start is enough. Returns null when
/// closed without starting.
Future<RecordSetup?> showRecordSetup(
  BuildContext context,
  List<Meeting> meetings, {
  String? startLang,
}) async {
  await ProjectStore.instance.load();
  await PrepStore.instance.load();
  final systemOk = await SystemAudio.instance.supported();
  if (!context.mounted) return null;
  return showModalBottomSheet<RecordSetup>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => RecordSetupSheet(
      meetings: meetings,
      systemOk: systemOk,
      startLang: startLang,
    ),
  );
}

class RecordSetupSheet extends StatefulWidget {
  const RecordSetupSheet({
    super.key,
    required this.meetings,
    required this.systemOk,
    this.findEvent,
    this.startLang,
  });

  /// Spoken language ticked on the home screen; wins over habits.
  final String? startLang;

  final List<Meeting> meetings;

  /// Whether this device can record its own sound.
  final bool systemOk;

  /// Finds the calendar event going on now (tests replace it).
  final Future<String?> Function()? findEvent;

  @override
  State<RecordSetupSheet> createState() => _RecordSetupSheetState();
}

class _RecordSetupSheetState extends State<RecordSetupSheet> {
  late RecordSuggestion _suggestion;
  late RecordSetup _setup;
  final _title = TextEditingController();
  String? _event;

  /// Choices the user changed by hand; a later suggestion (the calendar
  /// answering) must not overwrite them.
  final _touched = <String>{};
  bool _dontAsk = false;

  /// The saved set filled in, even when a choice was changed since.
  RecordPreset? _preset;

  /// Whether the detailed choices are open.
  bool _advanced = false;
  final _advancedKey = GlobalKey();

  /// The meeting prepared ahead for now, whose choices are filled in.
  MeetingPrep? _due;

  @override
  void initState() {
    super.initState();
    _suggestion = suggestFor(widget.meetings);
    _setup = _suggestion.toSetup(source: startSource(widget.systemOk));
    if (widget.startLang case final l?) {
      _setup.meetingLang = l;
      _touched.add('lang');
    }
    _due = applyDuePrep(_setup, systemOk: widget.systemOk);
    if (_due case final p?) {
      _touched.addAll([
        if (p.name.trim().isNotEmpty) 'title',
        if (p.meetingLang.isNotEmpty) 'lang',
        if (p.outputLang.isNotEmpty) 'out',
        if (p.meetingType.isNotEmpty) 'type',
        if (p.projectId.isNotEmpty) 'project',
      ]);
    } else {
      _preset = applyLastPreset(_setup, quickLang: widget.startLang);
      if (_preset != null) _touched.addAll(_presetFields);
    }
    _title.text = _setup.title;
    // The sheet shows at once; the calendar fills in when it answers.
    unawaited(_lookUpEvent());
    if (Settings.instance.liveStt == 'local' ||
        Settings.instance.liveOverLimit) {
      unawaited(
        LocalPacks.instance.refresh().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  /// The choices a saved set holds; the calendar must not change them.
  static const _presetFields = ['type', 'lang', 'out', 'project'];

  /// The set whose choices are all in place, if any.
  RecordPreset? get _inUse {
    final p = _preset;
    return p != null &&
            p.matches(
              _setup,
              micMode: _setup.micMode ?? Settings.instance.micMode,
              projects: openProjects(),
            )
        ? p
        : null;
  }

  void _usePreset(RecordPreset p) {
    setState(() {
      // Without a project of its own, the set leaves the suggested one, not
      // the one of a set tapped before.
      _setup.projectId = _suggestion.project.value;
      p.applyTo(_setup, projects: openProjects());
      _preset = p;
      _touched.addAll(_presetFields);
    });
    _fetchPack();
  }

  /// Saves the choices shown: into [into], or as a new set after asking its
  /// name.
  Future<void> _savePreset(RecordPreset? into) async {
    final s = Settings.instance;
    final name =
        into?.name ??
        await askPresetName(
          context,
          initial:
              s.presets.any((p) => p.name == t('type_${_setup.meetingType}'))
              ? ''
              : t('type_${_setup.meetingType}'),
        );
    if (name == null || !mounted) return;
    final p = RecordPreset.of(
      _setup,
      id: into?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      micMode: _setup.micMode ?? s.micMode,
    );
    await s.savePreset(p);
    if (!mounted) return;
    setState(() {
      _setup.micMode = p.micMode;
      _preset = p;
      _touched.addAll(_presetFields);
      // Back to the cards, where the new one is now marked.
      _advanced = false;
    });
  }

  void _openAdvanced(bool open) {
    setState(() => _advanced = open);
    if (!open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _advancedKey.currentContext;
      if (c != null && c.mounted) {
        Scrollable.ensureVisible(
          c,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
  }

  /// The choices in one line.
  String _summary() {
    final tree = ProjectStore.instance.tree;
    return [
      t('type_${_setup.meetingType}'),
      meetingLangName(_setup.meetingLang),
      '${t('output_lang')}: '
          '${reportLangName(_setup.outputLang)}',
      if (widget.systemOk) t('source_${_setup.source}'),
      if (_setup.projectId != null) tree.pathLabel(_setup.projectId),
    ].join(' · ');
  }

  /// The pack the language shown needs (Whisper for Việt + English or
  /// auto-detect) is fetched right away, without a question on Wi-Fi.
  void _fetchPack() => unawaited(
    prefetchPackFor(_setup.meetingLang).then((_) {
      if (mounted) setState(() {});
    }),
  );

  /// Says before recording when no words will show live, and why: live
  /// is off, no key, or on device without this language's pack. Also says
  /// when an online service stands in for a missing pack.
  Widget _packHint() => ListenableBuilder(
    listenable: LocalPacks.instance,
    builder: (_, _) => _packHintNow(),
  );

  Widget _packHintNow() {
    final s = Settings.instance;
    final packs = LocalPacks.instance;
    final pack = localPackFor(_setup.meetingLang, packs.installed);
    final packReady = pack != null && packs.installed.contains(pack.id);
    final live = chooseLive(
      chosen: s.liveChoice,
      packReady: packReady,
      cloud: s.cloudLive,
      overLimit: s.liveOverLimit,
    );
    final standIn =
        s.liveChoice == 'local' &&
        live.provider != null &&
        live.provider != 'local';
    if (live.off == null && !standIn) return const SizedBox.shrink();
    final lang = meetingLangName(_setup.meetingLang);
    final getting = pack != null && packs.downloading.containsKey(pack.id);
    final mb = pack == null ? '' : '${(pack.downloadBytes / 1e6).round()}';
    final meanwhile = standIn
        ? t('live_stand_in_short').replaceAll('{p}', liveLabel(live.provider!))
        : t('live_after_stop');
    final text = getting
        ? t('pack_auto_dl').replaceAll('{pack}', pack.name)
        : s.liveStt == 'local' && pack != null && !packReady
        ? '${t('pack_needed_for').replaceAll('{x}', lang).replaceAll('{pack}', pack.name).replaceAll('{mb}', mb)} $meanwhile'
        : standIn
        ? t('live_stand_in')
              .replaceAll('{x}', lang)
              .replaceAll('{p}', liveLabel(live.provider!))
        : switch (live.off!) {
            LiveOff.off => t('live_off_off'),
            LiveOff.noKey => t('live_off_key'),
            LiveOff.noPack => t('live_off_pack').replaceAll('{x}', lang),
            LiveOff.limit => t('live_off_limit'),
          };
    final wantsPack = s.liveStt == 'local';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
      child: Row(
        children: [
          Icon(
            standIn ? Icons.info_outline : Icons.subtitles_off_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.tertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
          if (wantsPack && pack != null && !packReady)
            Flexible(child: _packButton(pack))
          else if (!wantsPack || pack != null)
            Flexible(
              child: TextButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => wantsPack
                          ? const LanguagePacksScreen()
                          : const SettingsScreen(),
                    ),
                  );
                  await packs.refresh();
                  if (mounted) setState(() {});
                },
                child: Text(wantsPack ? t('download') : t('live_off_fix')),
              ),
            ),
        ],
      ),
    );
  }

  /// Downloads the meeting language's pack from here (after the space
  /// and mobile data checks), showing how far it got.
  Widget _packButton(LocalPack pack) => ListenableBuilder(
    listenable: LocalPacks.instance,
    builder: (context, _) {
      final f = LocalPacks.instance.downloading[pack.id];
      if (f != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('${(f * 100).round()}%'),
        );
      }
      return TextButton(
        onPressed: () async {
          await guidedPackDownload(context, pack);
          if (mounted) setState(() {});
        },
        child: Text(t('download')),
      );
    },
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _lookUpEvent() async {
    String? name;
    try {
      name = await (widget.findEvent ?? _eventNow)().timeout(
        const Duration(seconds: 5),
      );
    } catch (e) {
      debugPrint('calendar look-up before recording failed: $e');
    }
    if (name == null || name.isEmpty || !mounted) return;
    final next = suggestFor(widget.meetings, calendarEvent: name);
    setState(() {
      _event = name;
      _suggestion = next;
      final s = next.toSetup(source: _setup.source, calendarEvent: name);
      _setup.calendarEvent = name;
      if (!_touched.contains('type')) _setup.meetingType = s.meetingType;
      if (!_touched.contains('lang')) _setup.meetingLang = s.meetingLang;
      if (!_touched.contains('out')) _setup.outputLang = s.outputLang;
      if (!_touched.contains('project')) _setup.projectId = s.projectId;
      if (!_touched.contains('title')) _title.text = s.title;
    });
  }

  /// Name of the calendar event happening now, when the calendar is linked
  /// and readable without asking.
  static Future<String?> _eventNow() async {
    if (!Settings.instance.calendarLink) return null;
    final cal = CalendarService.instance;
    if (!await cal.ready()) return null;
    final now = DateTime.now();
    final list = await cal.events(
      now.subtract(const Duration(hours: 2)),
      now.add(const Duration(hours: 1)),
    );
    return matchEvent(list, now, now.add(const Duration(minutes: 30)))?.title;
  }

  /// What earlier meetings of the chosen project (or of the same recurring
  /// meeting) tell about this one.
  ProjectMemory _memory = ProjectMemory.none;
  String? _memoryKey;
  List<String> _expected = const [];

  void _recall() {
    if (!Settings.instance.autoGlossary) return;
    final title = _title.text.trim();
    final key = _setup.projectId ?? 'title:$title|$_event';
    if (key == _memoryKey) return;
    _memoryKey = key;
    _expected = const [];
    final tree = ProjectStore.instance.tree;
    final id = _setup.projectId;
    _memory = ProjectMemory.of(
      id != null
          ? widget.meetings.where((m) => tree.projectOf(m.id) == id)
          : earlierInSeries(
              Meeting(
                id: '',
                title: title,
                createdAt: DateTime.now(),
                audioFile: '',
                calendarEvent: _event,
              ),
              widget.meetings,
              tree,
            ),
    );
    if ((_setup.prep?.peopleCount ?? 0) == 0) {
      _expected = usualPeople(_memory);
    }
  }

  /// The latest analysed meeting of the chosen project (or of all meetings
  /// when none is chosen), for the open to-dos it left.
  Meeting? _previous() {
    final tree = ProjectStore.instance.tree;
    final list = [
      for (final m in widget.meetings)
        if (m.analysis != null &&
            (_setup.projectId == null ||
                tree.projectOf(m.id) == _setup.projectId))
          m,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.firstOrNull;
  }

  void _usePrep(MeetingPrep? p) {
    setState(() {
      final content = p?.contentOnly();
      _setup.prep = content == null || content.isEmpty ? null : content;
      final name = p?.name.trim() ?? '';
      if (name.isNotEmpty && !_touched.contains('title')) {
        _title.text = name;
      }
      if (p?.purpose == 'negotiate' && !_touched.contains('type')) {
        _setup.meetingType = 'negotiation';
      }
    });
  }

  Future<void> _openPrep() async {
    final p = await showMeetingPrep(
      context,
      _setup.prep ?? MeetingPrep(),
      previous: _previous(),
    );
    if (p != null && mounted) _usePrep(p);
  }

  bool _reading = false;

  /// How the last upload went; said in the card, as a message bar would be
  /// hidden behind this sheet.
  String _docNote = '';

  /// Adds documents to the preparation without opening it.
  Future<void> _uploadDocs() async {
    try {
      final got = await pickPrepDocs(
        onReading: () {
          if (mounted) setState(() => _reading = true);
        },
      );
      if (got == null) return;
      if (mounted && got.docs.isNotEmpty) {
        final p = _setup.prep?.copy() ?? MeetingPrep();
        addPrepDocs(p.docs, got.docs);
        _usePrep(p);
      }
      if (mounted) setState(() => _docNote = got.message);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  /// Adds pasted text to the preparation without opening it.
  Future<void> _pasteDoc() async {
    final p = _setup.prep?.copy() ?? MeetingPrep();
    final d = await pastePrepDoc(context, p.docs);
    if (d != null && mounted) _usePrep(p..docs.add(d));
  }

  Widget _prepCard() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final prep = _setup.prep;
    final ready = prep != null && !prep.isEmpty;
    final saved = PrepStore.instance.preps;
    return Card.outlined(
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      color: ready ? scheme.primaryContainer.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Icon(
              ready ? Icons.fact_check : Icons.fact_check_outlined,
              color: scheme.primary,
            ),
            title: Text(t('prep_title')),
            subtitle: Text(
              prepSummary(prep, withName: false),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: ready
                ? IconButton(
                    tooltip: t('prep_clear'),
                    icon: const Icon(Icons.close),
                    onPressed: () => _usePrep(null),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _openPrep,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                children: [
                  TextButton.icon(
                    key: const ValueKey('setup_doc_upload'),
                    icon: _reading
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file),
                    label: Text(t('doc_upload_short')),
                    onPressed: _reading ? null : _uploadDocs,
                  ),
                  TextButton.icon(
                    key: const ValueKey('setup_doc_paste'),
                    icon: const Icon(Icons.content_paste),
                    label: Text(t('doc_paste')),
                    onPressed: _pasteDoc,
                  ),
                ],
              ),
            ),
          ),
          if (_docNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(_docNote, style: theme.textTheme.bodySmall),
            ),
          if (!ready && saved.isNotEmpty)
            SizedBox(
              height: 44,
              child: DragRow(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  children: [
                    for (final p in saved.take(6))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.event_note_outlined,
                            size: 18,
                          ),
                          label: Text(
                            p.name.isEmpty ? t('prep_title') : p.name,
                          ),
                          onPressed: () => _usePrep(p.copy()),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _start() {
    if (_dontAsk) Settings.instance.setBool('askBeforeRecord', false);
    _setup.title = _title.text.trim();
    _setup.expected = (_setup.prep?.peopleCount ?? 0) == 0
        ? _expected
        : const [];
    final s = Settings.instance;
    unawaited(s.set('lastPreset', _preset?.id ?? ''));
    // The home button follows the set's language: it shows what the next
    // recording starts in.
    final lang = _setup.meetingLang;
    if (_preset != null && lang != s.quickLang) {
      unawaited(s.set('quickLang', lang));
    }
    Navigator.pop(context, _setup);
  }

  /// Badge for why a value was chosen; null once the user changed it or
  /// when it is simply the setting.
  String? _why(String key, HabitReason reason) {
    if (_touched.contains(key)) return null;
    return switch (reason) {
      HabitReason.calendar => t('why_calendar'),
      HabitReason.timeSlot => t('why_time_slot'),
      HabitReason.usual => t('why_usual'),
      HabitReason.setting => null,
    };
  }

  Future<String?> _pick(
    String title,
    Map<String, String> options,
    String current,
  ) => pickChoice(context, title, options, current);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tree = ProjectStore.instance.tree;
    final sug = _suggestion;
    _recall();
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              // The choices scroll; Start stays in sight on small screens.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      // Room for the scroll bar a computer shows.
                      padding: EdgeInsets.only(right: isDesktop ? 14 : 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            t('record_setup_title'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            Settings.instance.presets.isEmpty
                                ? t('preset_hint_empty')
                                : t('preset_hint'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (_event case final e?) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Icon(
                                  Icons.event,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    t('record_setup_event')
                                        .replaceAll('{e}', e),
                                    style: TextStyle(color: scheme.primary),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_due case final p?) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Icon(
                                  Icons.event_available,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    t('record_setup_prepared')
                                        .replaceAll(
                                          '{e}',
                                          p.name.isEmpty
                                              ? t('prep_title')
                                              : p.name,
                                        )
                                        .replaceAll(
                                          '{time}',
                                          fmtClock(p.startAt!),
                                        ),
                                    style: TextStyle(color: scheme.primary),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextField(
                            controller: _title,
                            textInputAction: TextInputAction.go,
                            onChanged: (_) => _touched.add('title'),
                            onSubmitted: (_) => _start(),
                            decoration: InputDecoration(
                              labelText: t('record_setup_name'),
                              hintText: t('record_setup_name_hint'),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 16),
                          PresetCards(
                            presets: Settings.instance.presets,
                            selected: _inUse?.id,
                            onPick: _usePreset,
                            onNew: () => _openAdvanced(true),
                            onChanged: () {
                              if (!mounted) return;
                              // Renamed or deleted: the one in use too.
                              setState(() {
                                _preset = Settings.instance.presets
                                    .where((p) => p.id == _preset?.id)
                                    .firstOrNull;
                              });
                            },
                          ),
                          const SizedBox(height: 12),
                          // What will be recorded, without opening anything.
                          Text(
                            _summary(),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          // Which microphone, once one is plugged in.
                          if (!_advanced &&
                              _setup.source != SoundSource.system.name)
                            const MicTile(),
                          _packHint(),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: ReadyTipsCard(
                              langs: [_setup.meetingLang],
                              skipPacks: true,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: TranslatePackTip(lang: _setup.meetingLang),
                          ),
                          if (!_memory.isEmpty)
                            MemoryCard(
                              // Another project: its own people and to-dos.
                              key: ValueKey(_memoryKey),
                              memory: _memory,
                              askPeople: (_setup.prep?.peopleCount ?? 0) == 0,
                              onPeople: (v) => _expected = v,
                              onDone: setTodoDone,
                            ),
                          _prepCard(),
                          ListTile(
                            key: _advancedKey,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.tune),
                            title: Text(t('preset_advanced')),
                            trailing: Icon(
                              _advanced ? Icons.expand_less : Icons.expand_more,
                            ),
                            onTap: () => _openAdvanced(!_advanced),
                          ),
                          if (_advanced) ...[
                            SetupOption(
                              icon: Icons.article_outlined,
                              label: t('meeting_type'),
                              value: t('type_${_setup.meetingType}'),
                              why: _why('type', sug.meetingType.reason),
                              onTap: () async {
                                final v = await pickMeetingType(
                                  context,
                                  _setup.meetingType,
                                );
                                if (v == null || !mounted) return;
                                setState(() {
                                  _touched.add('type');
                                  _setup.meetingType = v;
                                });
                              },
                            ),
                            SetupOption(
                              icon: Icons.record_voice_over_outlined,
                              label: t('meeting_lang'),
                              value: meetingLangName(_setup.meetingLang),
                              why: _why('lang', sug.meetingLang.reason),
                              onTap: () async {
                                final v = await pickMeetingLang(
                                  context,
                                  t('meeting_lang'),
                                  _setup.meetingLang,
                                );
                                if (v == null || !mounted) return;
                                setState(() {
                                  _touched.add('lang');
                                  _setup.meetingLang = v;
                                });
                                _fetchPack();
                                // The home button shows the same language.
                                Settings.instance.set('quickLang', v);
                              },
                            ),
                            SetupOption(
                              icon: Icons.translate,
                              label: t('output_lang'),
                              value: reportLangName(_setup.outputLang),
                              why: _why('out', sug.outputLang.reason),
                              onTap: () async {
                                final v = await pickReportLang(
                                  context,
                                  _setup.outputLang,
                                );
                                if (v == null || !mounted) return;
                                setState(() {
                                  _touched.add('out');
                                  _setup.outputLang = v;
                                });
                              },
                            ),
                            if (widget.systemOk)
                              SetupOption(
                                icon: Icons.graphic_eq,
                                label: t('sound_source'),
                                value: t('source_${_setup.source}'),
                                onTap: () async {
                                  final v = await _pick(t('sound_source'), {
                                    for (final x in SoundSource.values)
                                      x.name: t('source_${x.name}'),
                                  }, _setup.source);
                                  if (v == null || !mounted) return;
                                  setState(() => _setup.source = v);
                                },
                              ),
                            if (_setup.source != SoundSource.system.name)
                              const MicTile(always: true),
                            if (_setup.source != SoundSource.system.name)
                              SetupOption(
                                icon: Icons.settings_voice_outlined,
                                label: t('mic_mode'),
                                value: micModeLabel(
                                  _setup.micMode ?? Settings.instance.micMode,
                                ),
                                onTap: () async {
                                  final v = await _pick(
                                    t('mic_mode'),
                                    {
                                      for (final m in micModes)
                                        m: micModeLabel(m),
                                    },
                                    _setup.micMode ?? Settings.instance.micMode,
                                  );
                                  if (v == null || !mounted) return;
                                  setState(() => _setup.micMode = v);
                                },
                              ),
                            if (tree.projects.values.any((p) => !p.deleted))
                              SetupOption(
                                icon: Icons.folder_outlined,
                                label: t('projects'),
                                value: _setup.projectId == null
                                    ? t('project_none')
                                    : tree.pathLabel(_setup.projectId),
                                why: _why('project', sug.project.reason),
                                onTap: () async {
                                  final v = await pickProject(
                                    context,
                                    title: t('projects'),
                                    selected: _setup.projectId,
                                    noneLabel: t('project_none'),
                                  );
                                  if (v == null || !mounted) return;
                                  setState(() {
                                    _touched.add('project');
                                    _setup.projectId = v.id;
                                  });
                                },
                              ),
                            if (_preset != null && _inUse == null)
                              FilledButton.tonalIcon(
                                icon: const Icon(Icons.save_outlined),
                                label: Text(
                                  t('preset_update')
                                      .replaceAll('{x}', _preset!.name),
                                ),
                                onPressed: () => _savePreset(_preset),
                              ),
                            FilledButton.tonalIcon(
                              icon: const Icon(Icons.bookmark_add_outlined),
                              label: Text(t('preset_save')),
                              onPressed: () => _savePreset(null),
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _dontAsk,
                              onChanged: (v) =>
                                  setState(() => _dontAsk = v ?? false),
                              title: Text(t('record_setup_dont_ask')),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    autofocus: true,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    icon: const Icon(Icons.fiber_manual_record),
                    label: Text(t('record_setup_start')),
                    onPressed: _start,
                  ),
                  if (!isAndroid)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        t('record_setup_enter'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice: what it is, the value picked, and why it was suggested.
class SetupOption extends StatelessWidget {
  const SetupOption({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.why,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? why;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(value, style: TextStyle(color: scheme.onSurface)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (why != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 12,
                    color: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    why!,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Asks for one of [options] (code -> label), marking [current]. Returns
/// null when closed without choosing.
Future<String?> pickChoice(
  BuildContext context,
  String title,
  Map<String, String> options,
  String current,
) => showDialog<String>(
  context: context,
  builder: (c) => SimpleDialog(
    title: Text(title),
    children: [
      for (final e in options.entries)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, e.key),
          child: Row(
            children: [
              Icon(
                e.key == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(e.value)),
            ],
          ),
        ),
    ],
  ),
);
