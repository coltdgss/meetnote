import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../meeting_filter.dart';
import '../meeting_order.dart';
import '../models.dart';
import '../platform.dart';
import '../projects.dart';
import '../search.dart';
import '../services/audio_info.dart';
import '../services/local_backup.dart';
import '../services/meeting_alarms.dart';
import '../services/mic_watch.dart';
import '../services/pipeline.dart';
import '../services/prep_store.dart';
import '../services/record_habits.dart';
import '../services/storage_guard.dart';
import '../services/sync.dart';
import '../services/system_audio.dart';
import '../services/update_check.dart';
import '../settings.dart';
import '../services/wav_writer.dart';
import '../storage.dart';
import 'ask_screen.dart';
import 'consent_check.dart';
import 'dictionary_screen.dart';
import 'lang_board.dart';
import 'meeting_filter_bar.dart';
import 'meeting_screen.dart';
import 'my_context_screen.dart';
import 'pack_dialog.dart';
import 'projects_ui.dart';
import 'record_screen.dart';
import 'recording_host.dart';
import 'record_setup.dart';
import 'schedule_screen.dart';
import 'upcoming_card.dart';
import 'ready_tips.dart';
import 'settings_screen.dart';
import 'translate_ui.dart';
import 'usage_ring.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Meetings shown: the chosen project and search applied to [_all].
  List<Meeting> _meetings = [];
  List<Meeting> _all = [];
  bool _loading = true;
  bool _searching = false;
  final _search = TextEditingController();

  /// Time, status, people and language filters, and the order.
  final _filter = MeetingFilter();
  bool _wasSyncing = false;
  final _scaffold = GlobalKey<ScaffoldState>();

  /// Meetings picked with a long press, to move, send or delete together.
  /// Empty when not choosing.
  final Set<String> _picked = {};
  bool get _picking => _picked.isNotEmpty;

  @override
  void initState() {
    super.initState();
    Pipeline.instance.addListener(_reload);
    ProjectStore.instance.addListener(_applyFilter);
    SyncService.instance.addListener(_onSync);
    MeetingAlarms.instance.toRecord.addListener(_recordAsked);
    // Asked for before this page was there: a reminder started the app.
    WidgetsBinding.instance.addPostFrameCallback((_) => _recordAsked());
    ProjectStore.instance.load();
    MeetingOrder.instance.load().then((_) {
      _filter.sort = MeetingOrder.instance.sort;
      _applyFilter();
    });
    _reload();
    _tidyThenSync();
    LocalBackup.instance.dailyIfDue();
    _offerUpdate();
  }

  /// Removes what has been in the trash too long, then picks up what another
  /// phone added, and backs up this one.
  Future<void> _tidyThenSync() async {
    try {
      if (!SyncService.instance.running) {
        await MeetingStore.instance.tidyTrash();
      }
    } catch (e) {
      debugPrint('trash: $e');
    }
    await SyncService.instance.autoSync();
  }

  /// Once a day, tells about a newer app on GitHub.
  Future<void> _offerUpdate() async {
    if (isPlayEdition) return; // Google Play updates the app itself.
    final u = await UpdateCheck.instance.check(daily: true);
    if (u == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(updateSnackBar(u));
  }

  @override
  void dispose() {
    Pipeline.instance.removeListener(_reload);
    ProjectStore.instance.removeListener(_applyFilter);
    SyncService.instance.removeListener(_onSync);
    MeetingAlarms.instance.toRecord.removeListener(_recordAsked);
    _search.dispose();
    super.dispose();
  }

  void _onSync() {
    final running = SyncService.instance.running;
    if (_wasSyncing && !running) {
      _reload();
      // Meetings edited on two phones: say so, wherever the user is.
      final n = SyncService.instance.conflicts;
      if (n > 0) _toast(t('drive_conflicts').replaceAll('{n}', '$n'));
    }
    _wasSyncing = running;
  }

  List<Meeting> _filtered(List<Meeting> all) {
    final store = ProjectStore.instance;
    return _filter.apply(
      [
        for (final m in all)
          if (store.shows(m.id) && meetingMatches(m, _search.text)) m,
      ],
      defaultLang: Settings.instance.meetingLang,
      projectOf: store.tree.projectOf,
      projectOrder: store.tree.ordered(),
      manualOrder: MeetingOrder.instance.ids,
    );
  }

  /// The order is kept for next time.
  void _onFilterChanged() {
    if (_filter.sort != MeetingOrder.instance.sort) {
      MeetingOrder.instance.setSort(_filter.sort);
    }
    _applyFilter();
  }

  /// Ordering by hand: drag handles show, and nothing is being chosen.
  bool get _dragging => _filter.sort == MeetingSort.manual && !_picking;

  /// A meeting was dragged from [from] to [to] in the shown list.
  Future<void> _moved(int from, int to) async {
    final shown = [for (final m in _meetings) m.id];
    final moved = [...shown];
    final id = moved.removeAt(from);
    moved.insert(to, id);
    final newest = [..._all]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final all = [
      for (final m in manuallyOrdered(newest, MeetingOrder.instance.ids)) m.id,
    ];
    await MeetingOrder.instance.setIds(mergeManualOrder(all, shown, moved));
    _applyFilter();
  }

  void _applyFilter() {
    if (!mounted) return;
    setState(() {
      _meetings = _filtered(_all);
      _keepPickedShown();
    });
  }

  /// Picked meetings that left the list (filtered out, deleted, synced
  /// away) are no longer picked, so an action never touches unseen ones.
  void _keepPickedShown() {
    final shown = {for (final m in _meetings) m.id};
    _picked.retainWhere(shown.contains);
  }

  void _togglePick(Meeting m) => setState(() {
    if (!_picked.remove(m.id)) _picked.add(m.id);
  });

  void _endPicking() => setState(_picked.clear);

  List<Meeting> get _pickedMeetings => [
    for (final m in _meetings)
      if (_picked.contains(m.id)) m,
  ];

  Future<void> _movePicked() async {
    final moved = await moveMeetingsToProject(context, _picked.toList());
    if (moved) _endPicking();
  }

  Future<void> _renamePicked() => _rename(_picked.single);

  /// Renames one meeting. Not the one being recorded, whose screen saves
  /// it again and would bring the old name back.
  Future<void> _rename(String id) async {
    final m = await MeetingStore.instance.load(id);
    if (m == null || !mounted) return;
    final name = await askMeetingName(context, m);
    if (name == null) return;
    m.title = name;
    await MeetingStore.instance.save(m);
    _endPicking();
    await _reload();
  }

  Future<void> _sendPicked() async {
    final list = _pickedMeetings;
    _endPicking();
    await sendMeetings(context, list);
  }

  Future<void> _deletePicked() => _delete(_picked.toList());

  /// What can be done with one meeting, at the mouse: from a right click
  /// on its card or the card's ⋮ button.
  Future<void> _cardMenu(Meeting m, Offset at) async {
    final screen = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final spot = screen.globalToLocal(at);
    final recording = m.id == RecordScreen.activeId;
    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String text, {
      bool enabled = true,
    }) => PopupMenuItem(
      value: value,
      enabled: enabled,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Flexible(child: Text(text)),
        ],
      ),
    );
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromSize(spot & Size.zero, screen.size),
      items: [
        item('open', Icons.open_in_new, t('view')),
        item(
          'rename',
          Icons.drive_file_rename_outline,
          t('rename'),
          enabled: !recording,
        ),
        item('move', Icons.drive_file_move_outlined, t('move_to_project')),
        item('send', Icons.send_outlined, t('pack_send')),
        item('pick', Icons.checklist, t('pick_many')),
        const PopupMenuDivider(),
        item('delete', Icons.delete_outline, t('delete'), enabled: !recording),
      ],
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'open':
        await _open(m);
      case 'rename':
        await _rename(m.id);
      case 'move':
        await moveMeetingsToProject(context, [m.id]);
      case 'send':
        await sendMeetings(context, [m]);
      case 'pick':
        _togglePick(m);
      case 'delete':
        await _delete([m.id]);
    }
  }

  /// Deletes these meetings and their recordings, after asking. The one
  /// being recorded now is never deleted.
  Future<void> _delete(List<String> picked) async {
    final ids = [
      for (final id in picked)
        if (id != RecordScreen.activeId) id,
    ];
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(
          ids.length == 1
              ? t('delete_confirm')
              : t('delete_many_confirm').replaceAll('{n}', '${ids.length}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(c).colorScheme.error,
              foregroundColor: Theme.of(c).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = <String>[];
    for (final id in ids) {
      try {
        await MeetingStore.instance.trash(id);
        done.add(id);
      } catch (e) {
        debugPrint('delete $id failed: $e');
      }
    }
    _endPicking();
    if (!mounted) return;
    if (done.length < ids.length) {
      _toast(t('trash_failed'));
    } else {
      _offerUndo(done);
    }
    await _reload();
  }

  /// Says that meetings went to the trash, with a way back.
  void _offerUndo(List<String> ids) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(t('trashed_n').replaceAll('{n}', '${ids.length}')),
        persist: false,
        action: SnackBarAction(
          label: t('undo'),
          onPressed: () async {
            try {
              for (final id in ids) {
                await MeetingStore.instance.restoreFromTrash(id);
              }
            } catch (e) {
              debugPrint('undo delete failed: $e');
              _toast(t('trash_restore_failed'));
            }
            if (mounted) await _reload();
          },
        ),
      ),
    );
  }

  /// The list with a header over each month (ordered by date) or each
  /// project (ordered by project).
  List<Object> get _rows {
    final String Function(Meeting) group;
    switch (_filter.sort) {
      case MeetingSort.newest || MeetingSort.oldest:
        group = (m) => monthLabel(m.createdAt);
      case MeetingSort.project:
        final tree = ProjectStore.instance.tree;
        group = (m) {
          final p = tree.projectOf(m.id);
          return p == null ? t('project_none') : tree.pathLabel(p);
        };
      default:
        return _meetings;
    }
    final out = <Object>[];
    String? last;
    final counts = <String, int>{};
    for (final m in _meetings) {
      final k = group(m);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    for (final m in _meetings) {
      final k = group(m);
      if (k != last) {
        out.add('$k · ${t('meetings_n').replaceAll('{n}', '${counts[k]}')}');
        last = k;
      }
      out.add(m);
    }
    return out;
  }

  /// The app bar while choosing: how many are picked, and what can be done
  /// with them.
  AppBar _pickBar() {
    final all = _picked.length == _meetings.length;
    return AppBar(
      leading: IconButton(
        tooltip: t('cancel'),
        icon: const Icon(Icons.close),
        onPressed: _endPicking,
      ),
      title: Text(t('picked_n').replaceAll('{n}', '${_picked.length}')),
      actions: [
        IconButton(
          key: const ValueKey('pick_all'),
          tooltip: all ? t('pick_none') : t('pick_all'),
          icon: Icon(all ? Icons.deselect : Icons.select_all),
          onPressed: () => setState(() {
            if (all) {
              _picked.clear();
            } else {
              _picked.addAll([for (final m in _meetings) m.id]);
            }
          }),
        ),
        if (_picked.length == 1)
          IconButton(
            key: const ValueKey('pick_rename'),
            tooltip: t('rename'),
            icon: const Icon(Icons.drive_file_rename_outline),
            onPressed: _picked.single == RecordScreen.activeId
                ? null
                : _renamePicked,
          ),
        IconButton(
          key: const ValueKey('pick_move'),
          tooltip: t('move_to_project'),
          icon: const Icon(Icons.drive_file_move_outlined),
          onPressed: _movePicked,
        ),
        IconButton(
          key: const ValueKey('pick_send'),
          tooltip: t('pack_send'),
          icon: const Icon(Icons.send_outlined),
          onPressed: _sendPicked,
        ),
        IconButton(
          key: const ValueKey('pick_delete'),
          tooltip: t('delete'),
          icon: const Icon(Icons.delete_outline),
          onPressed: _deletePicked,
        ),
      ],
      // Filters stay usable while choosing: narrow, then pick all.
      bottom: _docked ? null : _filterBar(),
    );
  }

  /// Which project is shown, and the search box, under the app bar.
  PreferredSizeWidget? _filterBar() {
    final store = ProjectStore.instance;
    final label = store.unfiledOnly
        ? t('project_none')
        : store.tree.pathLabel(store.current);
    // Filters show with the search box, and stay while one narrows the
    // list so it never looks like meetings went missing.
    final filters =
        _searching || _filter.active > 0 || _filter.sort != MeetingSort.newest;
    if (label.isEmpty && !filters) return null;
    final empty = !_loading && _meetings.isEmpty && _all.isNotEmpty;
    final narrowed = _search.text.trim().isNotEmpty || _filter.active > 0;
    final count = !empty && narrowed && _meetings.isNotEmpty;
    return PreferredSize(
      preferredSize: Size.fromHeight(
        (label.isEmpty ? 0 : 40) +
            (_searching ? 56 : 0) +
            (filters ? meetingFilterBarHeight : 0) +
            (empty || count ? 28 : 0),
      ),
      child: Readable(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_searching)
                SizedBox(
                  height: 52,
                  child: TextField(
                    controller: _search,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: t('search_hint'),
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          setState(() => _searching = false);
                          _applyFilter();
                        },
                      ),
                    ),
                    onChanged: (_) => _applyFilter(),
                  ),
                ),
              if (filters)
                MeetingFilterBar(
                  filter: _filter,
                  meetings: _all,
                  onChanged: _onFilterChanged,
                ),
              if (label.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: InputChip(
                      avatar: Icon(
                        store.unfiledOnly ? Icons.inbox_outlined : Icons.folder,
                        size: 18,
                      ),
                      label: Text(label, overflow: TextOverflow.ellipsis),
                      onPressed: _docked
                          ? null
                          : () => _scaffold.currentState?.openDrawer(),
                      onDeleted: () => store.select(null),
                    ),
                  ),
                ),
              if (empty || count)
                SizedBox(
                  height: 28,
                  child: Text(
                    empty
                        ? t('no_results')
                        : t('found_n').replaceAll('{n}', '${_meetings.length}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reload() async {
    final list = await MeetingStore.instance.list();
    // A meeting still marked "recording" that is not being recorded now was
    // cut off (app killed or phone restarted): keep what was saved.
    for (var i = 0; i < list.length; i++) {
      if (!_cutOff(list[i])) continue;
      // The list was read a moment ago: a recording or report finished
      // since then must not be saved over with the older copy.
      final m = await MeetingStore.instance.load(list[i].id);
      if (m == null) continue;
      list[i] = m;
      if (!_cutOff(m)) continue;
      if (m.status == MeetingStatus.recording) {
        m.status = MeetingStatus.recorded;
        m.error = 'interrupted';
        if (m.audioFile.endsWith('.wav')) {
          try {
            await repairWavHeader(await MeetingStore.instance.audioPath(m));
          } catch (_) {}
        }
        if (m.livePending) {
          // Live lines were saved every 30 s; the sound after the last save
          // is in the file but not transcribed yet.
          try {
            final f = File(await MeetingStore.instance.audioPath(m));
            final secs = (await f.length() - 44) / 32000;
            final from = (m.durationSec - 5).clamp(0, secs).toDouble();
            if (secs - from > 1) {
              m.liveGaps.add(MicGap(start: from, end: secs, reason: 'live'));
              m.durationSec = secs.round();
            }
          } catch (_) {}
        }
        await _trySave(m);
      }
      // Processing cut off by the app being closed: a transcription job the
      // provider still holds is picked up again; anything else waits for the
      // user to retry instead of showing "processing" for ever.
      if (_stuck(m)) {
        if (m.status == MeetingStatus.transcribing && m.sttJob != null) {
          Pipeline.instance.process(m.id);
        } else {
          m.status = MeetingStatus.error;
          m.error = 'processing_interrupted';
          await _trySave(m);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _all = list;
      _meetings = _filtered(list);
      _keepPickedShown();
      _loading = false;
    });
  }

  /// Marked as being recorded or processed while nothing is doing so.
  static bool _cutOff(Meeting m) =>
      !Pipeline.instance.isRunning(m.id) &&
      (_stuck(m) ||
          m.status == MeetingStatus.recording && m.id != RecordScreen.activeId);

  static bool _stuck(Meeting m) =>
      m.status == MeetingStatus.transcribing ||
      m.status == MeetingStatus.analyzing;

  /// A save that fails here must not stop the list from showing.
  Future<void> _trySave(Meeting m) async {
    try {
      await MeetingStore.instance.save(m);
    } catch (e) {
      debugPrint('saving ${m.id} failed: $e');
    }
  }

  /// Processes a meeting again from the list: one that failed, or one
  /// saved but never processed.
  void _retry(Meeting m) {
    Pipeline.instance.process(
      m.id,
      transcribe: m.status != MeetingStatus.error || m.needsTranscript,
    );
  }

  Future<void> _open(Meeting m) async {
    // The meeting being recorded: back to the recording screen.
    if (m.id == RecordScreen.activeId && RecordingHost.instance.active) {
      RecordingHost.instance.show();
      return;
    }
    final deleted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => MeetingScreen(meetingId: m.id)),
    );
    if (deleted == true && mounted) _offerUndo([m.id]);
    _reload();
  }

  /// Start was pressed on a reminder or in the calendar.
  Future<void> _recordAsked() async {
    final asked = MeetingAlarms.instance.toRecord;
    final p = asked.value;
    if (p == null || !mounted) return;
    asked.value = null;
    await _record(prepared: p);
  }

  Future<void> _record({MeetingPrep? prepared}) async {
    // One recording at a time: while one goes on, bring it back.
    final host = RecordingHost.instance;
    if (host.active) {
      host.show();
      return;
    }
    // Choices are filled in from past meetings; the sheet only asks when
    // the user wants it (Settings > ask before recording).
    // The spoken language is the one shown on the button next to
    // the record button.
    final lang = Settings.instance.quickLang;
    final RecordSetup? setup;
    if (prepared != null) {
      // Prepared ahead: everything is chosen, so it starts at once.
      await ProjectStore.instance.load();
      final systemOk = await SystemAudio.instance.supported();
      setup = suggestFor(_all).toSetup(source: startSource(systemOk))
        ..meetingLang = lang;
      applyDuePrep(setup, systemOk: systemOk, prep: prepared);
      if (!mounted) return;
    } else if (Settings.instance.askBeforeRecord) {
      setup = await showRecordSetup(context, _all, startLang: lang);
      if (setup == null || !mounted) return;
    } else {
      await ProjectStore.instance.load();
      final systemOk = await SystemAudio.instance.supported();
      setup = suggestFor(_all).toSetup(source: startSource(systemOk))
        ..meetingLang = lang;
      // A meeting prepared for now brings its own choices; otherwise the
      // saved set used last does.
      await PrepStore.instance.load();
      if (applyDuePrep(setup, systemOk: systemOk) == null) {
        applyLastPreset(setup, quickLang: lang);
      }
      if (!mounted) return;
    }
    await askLiveTranslate(context);
    if (!mounted) return;
    // Recording people without their agreement can be against the law:
    // ask before every recording (unless the preparation already says so).
    if (!await confirmRecordingConsent(context, setup) || !mounted) return;
    final started = host.start(setup);
    // The prepared meeting is done with: it leaves "Coming up".
    if (setup.prepId case final id?) {
      unawaited(PrepStore.instance.markUsed(id));
    }
    // The new meeting shows in the list while it is recorded.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) _reload();
    });
    final id = await started;
    if (!mounted) return;
    await _reload();
    if (id == null || !mounted) return;
    final nav = Navigator.of(context);
    // Back to the list at once: the meeting is saved and analysed in the
    // background, and a toast (or a notification) says when it is ready.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            Settings.instance.autoProcess
                ? t('stopped_processing')
                : t('stopped_saved'),
          ),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: t('view'),
            onPressed: () => nav.push(
              MaterialPageRoute(builder: (_) => MeetingScreen(meetingId: id)),
            ),
          ),
        ),
      );
  }

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty || files.first.path == null) return;
    try {
      await _importFile(files.first.name, File(files.first.path!));
    } finally {
      // The picker copies the file into the app's cache first; that copy
      // is not needed once the meeting holds its own.
      if (isAndroid) {
        try {
          await FilePicker.clearTemporaryFiles();
        } catch (e) {
          debugPrint('picker cache not cleared: $e');
        }
      }
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _importFile(String name, File src) async {
    // Checked before copying: a copy that runs out of space half-way
    // leaves a broken meeting.
    final size = await src.length();
    final free = await MicPlatform.freeBytes();
    if (free != null && free - size < storageReserveBytes) {
      _toast(t('import_no_space'));
      return;
    }
    // The spoken language decides how the file is transcribed: suggested
    // from habits, asked like before recording unless the user turned the
    // question off. Closing the question keeps the suggestion.
    await ProjectStore.instance.load();
    var lang = suggestFor(_all).meetingLang.value;
    if (Settings.instance.askBeforeRecord && mounted) {
      lang =
          await pickMeetingLang(
            context,
            '${t('meeting_lang')} · $name',
            lang,
          ) ??
          lang;
    }
    final store = MeetingStore.instance;
    final id = store.newId();
    final ext = audioExtension(name);
    final m = Meeting(
      id: id,
      title: '# $name',
      createdAt: DateTime.now(),
      audioFile: 'audio.$ext',
      meetingLang: lang,
    );
    try {
      final dest = '${(await store.dirFor(id)).path}/${m.audioFile}';
      await src.copy(dest);
      m.durationSec = await audioDurationSec(dest);
      await store.save(m);
    } catch (e) {
      debugPrint('import failed: $e');
      // Nothing half-copied is left behind.
      try {
        await store.delete(id);
      } catch (_) {}
      _toast(t('import_failed'));
      return;
    }
    // Imported into the project being viewed.
    final project = ProjectStore.instance.current;
    if (project != null) await ProjectStore.instance.assign([id], project);
    if (Settings.instance.autoProcess) Pipeline.instance.process(id);
    _toast(t('imported'));
    if (mounted) await _reload();
  }

  /// Wide computer windows show the projects beside the list all the time.
  bool get _docked => isDesktop && MediaQuery.sizeOf(context).width >= 1100;

  Future<void> _openSettings() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    if (mounted) setState(() {});
  }

  /// A button's name, with its key on a computer.
  static String _tip(String name, String key) =>
      isDesktop ? '$name (Ctrl+$key)' : name;

  @override
  Widget build(BuildContext context) {
    // Back leaves choosing before it leaves the app.
    return PopScope(
      canPop: !_picking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endPicking();
      },
      child: !isDesktop
          ? _scaffoldBody(context)
          : CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                    _record,
                const SingleActivator(LogicalKeyboardKey.keyO, control: true):
                    _import,
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  control: true,
                ): () =>
                    setState(() => _searching = true),
                const SingleActivator(LogicalKeyboardKey.comma, control: true):
                    _openSettings,
                if (_picking)
                  const SingleActivator(LogicalKeyboardKey.escape): _endPicking,
              },
              child: Focus(autofocus: true, child: _scaffoldBody(context)),
            ),
    );
  }

  Widget _scaffoldBody(BuildContext context) {
    final rows = _rows;
    // On a phone the name and five buttons do not fit: the two used least
    // go behind one.
    final narrow = MediaQuery.sizeOf(context).width < 460;
    void openDictionary() =>
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const DictionaryScreen()));
    return Scaffold(
      key: _scaffold,
      drawer: _docked
          ? null
          : ProjectDrawer(meetings: _all, onTrashChanged: _reload),
      appBar: _picking
          ? _pickBar()
          : AppBar(
              // All the room there is for the name on a phone.
              titleSpacing: narrow ? 0 : null,
              title: const BrandTitle(),
              actions: [
                const UsageRing(),
                IconButton(
                  tooltip: _tip(t('search'), 'F'),
                  icon: const Icon(Icons.search),
                  onPressed: () => setState(() => _searching = !_searching),
                ),
                IconButton(
                  tooltip: t('ask_title'),
                  icon: const Icon(Icons.question_answer_outlined),
                  onPressed: () {
                    final store = ProjectStore.instance;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AskScreen(
                          meetings: _meetings,
                          scope: store.unfiledOnly
                              ? t('project_none')
                              : store.tree.pathLabel(store.current),
                        ),
                      ),
                    );
                  },
                ),
                if (!isPlayEdition && !narrow)
                  IconButton(
                    tooltip: t('dictionary'),
                    icon: const Icon(Icons.translate),
                    onPressed: openDictionary,
                  ),
                if (isPlayEdition || !narrow)
                  IconButton(
                    tooltip: _tip(t('import_audio'), 'O'),
                    icon: const Icon(Icons.upload_file),
                    onPressed: _import,
                  ),
                IconButton(
                  tooltip: _tip(t('settings'), ','),
                  icon: const Icon(Icons.settings),
                  onPressed: _openSettings,
                ),
                if (!isPlayEdition && narrow)
                  PopupMenuButton<VoidCallback>(
                    key: const ValueKey('home_more'),
                    onSelected: (open) => open(),
                    itemBuilder: (_) => [
                      for (final (icon, name, open) in [
                        (Icons.upload_file, 'import_audio', _import),
                        (Icons.translate, 'dictionary', openDictionary),
                      ])
                        PopupMenuItem(
                          value: open,
                          child: Row(
                            children: [
                              Icon(icon),
                              const SizedBox(width: 12),
                              Flexible(child: Text(t(name))),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
              bottom: _docked ? null : _filterBar(),
            ),
      body: _besideProjects(
        Readable(
          child: SafeArea(
            top: false,
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) => Column(
                children: [
                  // Beside the docked projects the search belongs to the list:
                  // in the app bar it would push the projects down.
                  if (_docked) ?_filterBar(),
                  // With large text or on a small phone the cards could fill
                  // the page: they scroll, and one meeting still shows.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: _all.isEmpty
                          ? box.maxHeight
                          : math.max(box.maxHeight * .6, box.maxHeight - 72),
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        children: [
                          if (!_picking)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                              child: UpcomingCard(
                                onStart: (p) => _record(prepared: p),
                                onOpen: (p) =>
                                    showScheduleMeeting(context, initial: p),
                              ),
                            ),
                          // Out of the way while looking for a meeting.
                          if (!_picking && !_searching)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
                              child: PrepareTile(),
                            ),
                          if (!_picking)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
                              child: ReadyTipsCard(max: 1),
                            ),
                          if (!_picking)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: TranslatePackTip(),
                            ),
                          if (!_picking && !_loading)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: ContextSuggestCard(meetings: _all),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _meetings.isEmpty
                        ? _EmptyHome()
                        : _dragging
                        ? ReorderableListView.builder(
                            key: const ValueKey('manual_list'),
                            buildDefaultDragHandles: false,
                            padding: EdgeInsets.fromLTRB(
                              12,
                              4,
                              12,
                              MediaQuery.paddingOf(context).bottom +
                                  (isDesktop ? 24 : 96),
                            ),
                            header: Padding(
                              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                              child: Text(
                                t('manual_hint'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            footer: const Padding(
                              padding: EdgeInsets.only(top: 16),
                              child: Center(child: Watermark()),
                            ),
                            itemCount: _meetings.length,
                            onReorderItem: _moved,
                            itemBuilder: (_, i) {
                              final m = _meetings[i];
                              return _MeetingCard(
                                key: ValueKey('drag_${m.id}'),
                                meeting: m,
                                onTap: () => _open(m),
                                onLongPress: () => _togglePick(m),
                                onRetry: () => _retry(m),
                                onMenu: isDesktop
                                    ? (at) => _cardMenu(m, at)
                                    : null,
                                dragHandle: ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(Icons.drag_handle),
                                  ),
                                ),
                              );
                            },
                          )
                        : RefreshIndicator(
                            onRefresh: _reload,
                            child: ListView.builder(
                              padding: EdgeInsets.fromLTRB(
                                12,
                                4,
                                12,
                                MediaQuery.paddingOf(context).bottom +
                                    (isDesktop ? 24 : 96),
                              ),
                              itemCount: rows.length + 1,
                              itemBuilder: (_, i) {
                                if (i == rows.length) {
                                  return const Padding(
                                    padding: EdgeInsets.only(top: 16),
                                    child: Center(child: Watermark()),
                                  );
                                }
                                final row = rows[i];
                                if (row is String) return _MonthHeader(row);
                                final m = row as Meeting;
                                return _MeetingCard(
                                  meeting: m,
                                  picking: _picking,
                                  picked: _picked.contains(m.id),
                                  onTap: () =>
                                      _picking ? _togglePick(m) : _open(m),
                                  onLongPress: () => _togglePick(m),
                                  onRetry: () => _retry(m),
                                  onMenu: isDesktop
                                      ? (at) => _cardMenu(m, at)
                                      : null,
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      // On a computer the buttons have their own bar: floating over the
      // list they hid the buttons of the meetings under them.
      bottomNavigationBar: _picking || !isDesktop
          ? null
          : Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _recordControls(),
                ),
              ),
            ),
      floatingActionButton: _picking || isDesktop
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: _recordControls()),
    );
  }

  /// Opens the board of spoken languages for the next recordings, then gets
  /// the speech pack they need.
  Future<void> _pickLangs() async {
    final s = Settings.instance;
    final before = s.quickLang;
    await showLangBoard(
      context,
      current: before,
      // Saved at each tick, so closing the board any way keeps it.
      onChanged: (v) => unawaited(s.setQuickLang(v)),
    );
    final now = s.quickLang;
    if (now != before) unawaited(prefetchPackFor(now));
  }

  /// The spoken language and the record button.
  List<Widget> _recordControls() => [
    Flexible(
      child: ListenableBuilder(
        listenable: Settings.instance,
        builder: (_, _) => LangBoardButton(
          current: Settings.instance.quickLang,
          height: isDesktop ? 48 : 56,
          onPressed: _pickLangs,
        ),
      ),
    ),
    const SizedBox(width: 12),
    if (isDesktop)
      Tooltip(
        message: _tip(t('record'), 'N'),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 24),
          ),
          onPressed: _record,
          icon: const Icon(Icons.mic),
          label: Text(t('record')),
        ),
      )
    else
      FloatingActionButton.extended(
        onPressed: _record,
        icon: const Icon(Icons.mic),
        label: Text(t('record')),
      ),
  ];

  Widget _besideProjects(Widget list) => !_docked
      ? list
      : Row(
          children: [
            ProjectDrawer(
              meetings: _all,
              docked: true,
              onTrashChanged: _reload,
            ),
            const VerticalDivider(width: 1),
            Expanded(child: list),
          ],
        );
}

/// "Tháng 12/2026 · 5 cuộc họp" over the meetings of a month.
class _MonthHeader extends StatelessWidget {
  const _MonthHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

/// One meeting in the list: title, date, length and who spoke.
class _MeetingCard extends StatelessWidget {
  const _MeetingCard({
    super.key,
    required this.meeting,
    required this.onTap,
    required this.onLongPress,
    required this.onRetry,
    this.onMenu,
    this.picking = false,
    this.picked = false,
    this.dragHandle,
  });

  /// Shown at the end while meetings are ordered by hand.
  final Widget? dragHandle;
  final Meeting meeting;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onRetry;

  /// Opens the meeting's menu at this spot of the window (computers only).
  final void Function(Offset at)? onMenu;

  /// Choosing several meetings: a tap picks instead of opening.
  final bool picking;
  final bool picked;

  @override
  Widget build(BuildContext context) {
    final m = meeting;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final speakers = meetingSpeakers(m);
    final scheme = theme.colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: picked ? scheme.primaryContainer : null,
      shape: picked
          ? switch (theme.cardTheme.shape) {
              final RoundedRectangleBorder b => b.copyWith(
                side: BorderSide(color: scheme.primary, width: 2),
              ),
              _ => null,
            }
          : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTapUp: onMenu == null
            ? null
            : (d) => onMenu!(d.globalPosition),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              if (picking) ...[
                Icon(
                  picked ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: picked ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayTitle(m),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (Pipeline.instance.unseen.contains(m.id)) ...[
                          const SizedBox(width: 6),
                          const _NewBadge(),
                        ],
                        if (MeetingStore.instance.conflicts.contains(m.id)) ...[
                          const SizedBox(width: 6),
                          const _NewBadge(conflict: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(Icons.schedule, size: 14, color: muted?.color),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${fmtDate(m.createdAt)} · ${fmtTime(m.durationSec)}',
                            style: muted,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (speakers.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          _AvatarStack(speakers),
                        ],
                      ],
                    ),
                    if (m.toConfirm &&
                        m.status == MeetingStatus.done &&
                        speakers.any((s) => s.name == null)) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.touch_app_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              t('confirm_home'),
                              style: muted?.copyWith(color: scheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ],
                    // What is being done now, so a meeting being analysed
                    // in the background never looks stuck.
                    if (Pipeline.instance.running[m.id] case final step?) ...[
                      const SizedBox(height: 4),
                      Text(
                        t('step_$step'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (picking)
                const SizedBox.shrink()
              else if (_canRetry(m))
                IconButton(
                  key: ValueKey('retry_${m.id}'),
                  tooltip: m.status == MeetingStatus.error
                      ? t('retry')
                      : t('process_now'),
                  icon: Icon(
                    m.status == MeetingStatus.error
                        ? Icons.refresh
                        : Icons.play_circle_outline,
                    color: m.status == MeetingStatus.error
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                  onPressed: onRetry,
                )
              else
                StatusChip(meeting: m),
              if (onMenu case final open? when !picking)
                Builder(
                  builder: (c) => IconButton(
                    key: ValueKey('more_${m.id}'),
                    tooltip: MaterialLocalizations.of(c).showMenuTooltip,
                    icon: const Icon(Icons.more_vert),
                    onPressed: () {
                      final box = c.findRenderObject()! as RenderBox;
                      open(box.localToGlobal(box.size.center(Offset.zero)));
                    },
                  ),
                ),
              ?dragHandle,
            ],
          ),
        ),
      ),
    );
  }
}

/// Failed, or saved and never processed, and not being processed now.
bool _canRetry(Meeting m) =>
    !Pipeline.instance.isRunning(m.id) &&
    m.id != RecordScreen.activeId &&
    (m.status == MeetingStatus.error || m.status == MeetingStatus.recorded);

/// "New": the report was finished while away and not opened yet.
/// With [conflict]: "2 copies", edited on two phones, open it to choose.
class _NewBadge extends StatelessWidget {
  const _NewBadge({this.conflict = false});
  final bool conflict;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: conflict ? scheme.tertiary : scheme.primary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        t(conflict ? 'conflict_badge' : 'new_badge'),
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: conflict ? scheme.onTertiary : scheme.onPrimary),
      ),
    );
  }
}

/// Overlapping speaker avatars, at most four, then "+N".
class _AvatarStack extends StatelessWidget {
  const _AvatarStack(this.speakers);
  final List<SpeakerInfo> speakers;

  @override
  Widget build(BuildContext context) {
    const size = 20.0, step = 14.0;
    final shown = speakers.take(4).toList();
    final extra = speakers.length - shown.length;
    final bg = Theme.of(context).colorScheme.surfaceContainerLow;
    return SizedBox(
      height: size,
      width: step * (shown.length - 1) + size + (extra > 0 ? 24 : 0),
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: bg, width: 1.5),
                ),
                child: SpeakerAvatar(shown[i], size: size - 3),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: step * (shown.length - 1) + size + 4,
              top: 3,
              child: Text(
                '+$extra',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyHome extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    // Scrolls when a low window has no room for all of it.
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(size: 88),
          const SizedBox(height: 20),
          Text(t('no_meetings'), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          const Watermark(),
        ],
      ),
    ),
  );
}
