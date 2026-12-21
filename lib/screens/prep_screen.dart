/// The meeting preparation popup (会議の準備): purpose and goal, parties
/// and people, agenda, materials. Everything is optional.
library;

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../models.dart';
import '../platform.dart';
import '../services/doc_text.dart';
import '../services/people.dart';
import '../services/prep_store.dart';
import '../services/upcoming.dart';
import '../storage.dart';
import 'widgets.dart' show fmtDate;

/// Opens the preparation popup on a copy of [initial]. Returns the edited
/// preparation when closed with Done, null when closed with ✕. [previous]
/// is the last meeting of the same project, for its open to-dos.
Future<MeetingPrep?> showMeetingPrep(
  BuildContext context,
  MeetingPrep initial, {
  Meeting? previous,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  return showDialog<MeetingPrep>(
    context: context,
    barrierDismissible: false,
    builder: (c) {
      // Read here: inside the dialog the keyboard inset is already taken out.
      final screen = PrepScreen(
        initial: initial,
        previous: previous,
        keyboardOpen: MediaQuery.viewInsetsOf(c).bottom > 0,
      );
      return wide
          ? Dialog(
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 760,
                  maxHeight: 820,
                ),
                child: screen,
              ),
            )
          : Dialog.fullscreen(child: screen);
    },
  );
}

/// Short line about what a preparation holds, e.g. "2 parties · 6 people ·
/// 4 items · 60 min"; [empty] when nothing is filled in.
String prepSummary(MeetingPrep? p, {String? empty, bool withName = true}) {
  if (p == null || p.isEmpty) return empty ?? t('prep_none_yet');
  final items = p.agendaItems;
  return [
    if (withName && p.name.isNotEmpty) p.name,
    if (p.purpose.isNotEmpty) t('purpose_${p.purpose}'),
    if (p.partyCount > 0 || p.peopleCount > 0)
      t('prep_count')
          .replaceAll('{p}', '${p.partyCount}')
          .replaceAll('{n}', '${p.peopleCount}'),
    if (items.isNotEmpty)
      t('prep_agenda_count')
          .replaceAll('{n}', '${items.length}')
          .replaceAll('{m}', '${p.plannedMinutes}'),
  ].join(' · ');
}

class PrepScreen extends StatefulWidget {
  const PrepScreen({
    super.key,
    required this.initial,
    this.previous,
    this.keyboardOpen = false,
  });

  final MeetingPrep initial;
  final Meeting? previous;

  /// The on-screen keyboard is up: the bottom bar steps aside for it.
  final bool keyboardOpen;

  @override
  State<PrepScreen> createState() => _PrepScreenState();
}

class _PrepScreenState extends State<PrepScreen> with WidgetsBindingObserver {
  late MeetingPrep _p;
  final _goal = TextEditingController();
  final _location = TextEditingController();
  final _materials = TextEditingController();
  final _terms = TextEditingController();
  final _carry = TextEditingController();
  List<String> _known = [];

  /// Messages show inside the popup, above its own bottom bar.
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  ScaffoldMessengerState get _messenger => _messengerKey.currentState!;

  /// The preparation as it was opened, to tell whether anything changed.
  late String _start;

  String _snapshot() => jsonEncode(_collect().toJson()..remove('updatedAt'));

  /// Closes with ✕ or Back: asks first when something was changed.
  Future<void> _close() async {
    if (_snapshot() == _start) {
      _finish();
      Navigator.pop(context);
      return;
    }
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
            onPressed: () => Navigator.pop(c, 'done'),
            child: Text(t('prep_done')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      _finish();
      Navigator.pop(context);
    }
    if (choice == 'done') _done();
  }

  @override
  void initState() {
    super.initState();
    _fill(widget.initial.copy());
    _start = _snapshot();
    _draftSaved = _start;
    WidgetsBinding.instance.addObserver(this);
    _draftTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_keepDraft()),
    );
    unawaited(_lookForDraft());
    PeopleStore.instance.load().then((list) {
      if (mounted) setState(() => _known = [for (final p in list) p.name]);
    });
    unawaited(_loadRosters());
  }

  /// People lists of earlier meetings and saved preparations, offered to
  /// use again.
  List<PastRoster> _rosters = [];

  Future<void> _loadRosters() async {
    try {
      final meetings = await MeetingStore.instance.list();
      final preps = await PrepStore.instance.load();
      final list = pastRosters(
        meetings,
        preps,
        unnamedParty: t('roster_invited'),
      );
      if (mounted) setState(() => _rosters = list);
    } catch (e) {
      debugPrint('past people lists unreadable: $e');
    }
  }

  void _fill(MeetingPrep p) {
    _p = p;
    _folded
      ..clear()
      ..addAll(p.peopleCount > 8 ? p.parties : const []);
    _goal.text = p.goal;
    _location.text = p.location;
    _materials.text = p.materials;
    _terms.text = p.terms.join('\n');
    _carry.text = p.carryOver.join('\n');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    for (final c in [_goal, _location, _materials, _terms, _carry]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The preparation with the text boxes read in.
  /// A copy of the preparation with the text boxes read in and blank
  /// rows left out; what is on screen is not touched.
  MeetingPrep _collect() => _p.copy()
    ..goal = _goal.text.trim()
    ..location = _location.text.trim()
    ..materials = _materials.text.trim()
    ..terms = splitItems(_terms.text, commas: false)
    ..carryOver = splitItems(_carry.text, commas: false)
    ..parties.removeWhere((x) => x.name.trim().isEmpty && x.people.isEmpty)
    ..agenda.removeWhere((a) => a.title.trim().isEmpty);

  void _done() {
    _finish();
    Navigator.pop(context, _collect());
  }

  // ── Draft ─────────────────────────────────────────────────────────────

  Timer? _draftTimer;
  String? _draftSaved;

  /// A draft from an earlier session that was not finished.
  MeetingPrep? _offer;

  Future<void> _keepDraft() async {
    final now = _snapshot();
    if (now == _draftSaved) return;
    _draftSaved = now;
    if (now == _start) {
      await PrepStore.instance.clearDraft();
    } else {
      await PrepStore.instance.saveDraft(_collect());
    }
  }

  Future<void> _lookForDraft() async {
    final d = await PrepStore.instance.loadDraft();
    if (d == null || !mounted) return;
    final age = DateTime.now().difference(d.updatedAt ?? DateTime(2000));
    final same = jsonEncode(d.toJson()..remove('updatedAt')) == _start;
    if (age > const Duration(days: 7) || same || d.isEmpty) {
      await PrepStore.instance.clearDraft();
      return;
    }
    setState(() => _offer = d);
  }

  /// The popup is closing: the draft is no longer needed.
  void _finish() {
    _draftTimer?.cancel();
    _draftSaved = null;
    unawaited(PrepStore.instance.clearDraft());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_keepDraft());
    }
  }

  Widget _draftBanner() {
    final d = _offer!;
    return MaterialBanner(
      leading: const Icon(Icons.restore),
      content: Text(
        t('prep_draft_found').replaceAll('{t}', fmtDate(d.updatedAt!)),
      ),
      actions: [
        TextButton(
          onPressed: () {
            setState(() => _offer = null);
            unawaited(PrepStore.instance.clearDraft());
          },
          child: Text(t('prep_ignore')),
        ),
        FilledButton.tonal(
          onPressed: () => setState(() {
            _fill(d..updatedAt = null);
            _offer = null;
          }),
          child: Text(t('prep_restore')),
        ),
      ],
    );
  }

  Future<void> _saveForLater() async {
    final name = TextEditingController(text: _p.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('prep_save_template')),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: t('prep_template_name'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.pop(c, true),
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
    final typed = name.text.trim();
    name.dispose();
    if (ok != true || !mounted) return;
    final saved = await PrepStore.instance.save(_collect()..name = typed);
    if (!mounted) return;
    setState(() {
      _p
        ..name = typed
        ..id = saved.id;
    });
    _messenger.showSnackBar(SnackBar(content: Text(t('prep_saved'))));
  }

  Future<void> _openSaved() async {
    final list = await PrepStore.instance.load();
    if (!mounted) return;
    final picked = await pickSavedPrep(context, list);
    if (picked == null || !mounted) return;
    setState(() => _fill(picked.copy()));
  }

  void _pullCarryOver() {
    final prev = widget.previous;
    final lines = prev == null ? const <String>[] : carryOverFrom(prev);
    if (lines.isEmpty) {
      _messenger.showSnackBar(SnackBar(content: Text(t('prep_carry_none'))));
      return;
    }
    final have = splitItems(_carry.text, commas: false);
    _carry.text = [
      ...have,
      ...lines.where((l) => !have.contains(l)),
    ].join('\n');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final typing = widget.keyboardOpen;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: DefaultTabController(
        length: 4,
        child: ScaffoldMessenger(
          key: _messengerKey,
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: t('cancel'),
                onPressed: _close,
              ),
              titleSpacing: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('prep_title')),
                  Text(
                    prepSummary(_p, empty: t('prep_subtitle')),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              actions: [
                PopupMenuButton<String>(
                  onSelected: (v) => switch (v) {
                    'open' => _openSaved(),
                    'save' => _saveForLater(),
                    _ => setState(() => _fill(MeetingPrep())),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'open',
                      child: ListTile(
                        leading: const Icon(Icons.folder_open_outlined),
                        title: Text(t('prep_open_saved')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'save',
                      child: ListTile(
                        leading: const Icon(Icons.bookmark_add_outlined),
                        title: Text(t('prep_save_template')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'clear',
                      child: ListTile(
                        leading: const Icon(Icons.restart_alt),
                        title: Text(t('prep_clear')),
                      ),
                    ),
                  ],
                ),
              ],
              bottom: TabBar(
                isScrollable: false,
                labelPadding: EdgeInsets.zero,
                tabs: [
                  Tab(
                    icon: const Icon(Icons.flag_outlined),
                    text: t('prep_tab_overview'),
                  ),
                  Tab(
                    icon: _badge(
                      const Icon(Icons.groups_outlined),
                      _p.peopleCount,
                    ),
                    text: t('prep_tab_people'),
                  ),
                  Tab(
                    icon: _badge(
                      const Icon(Icons.format_list_numbered),
                      _p.agendaItems.length,
                    ),
                    text: t('prep_tab_agenda'),
                  ),
                  Tab(
                    icon: const Icon(Icons.description_outlined),
                    text: t('prep_tab_materials'),
                  ),
                ],
              ),
            ),
            body: Column(
              children: [
                if (_offer != null) _draftBanner(),
                Expanded(
                  child: TabBarView(
                    children: [
                      _overview(),
                      _people(),
                      _agenda(),
                      _materialsTab(),
                    ],
                  ),
                ),
              ],
            ),
            // The keyboard needs the room while typing; Done comes back after.
            bottomNavigationBar: typing
                ? null
                : SafeArea(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: scheme.outlineVariant),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              t('prep_subtitle'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.icon(
                            icon: const Icon(Icons.check),
                            label: Text(t('prep_done')),
                            onPressed: _done,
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

  Widget _badge(Widget icon, int n) =>
      n == 0 ? icon : Badge(label: Text('$n'), child: icon);

  // ── Overview ──────────────────────────────────────────────────────────

  Widget _overview() {
    return _Page(
      children: [
        _Section(
          icon: Icons.track_changes,
          title: t('prep_purpose'),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in prepPurposes)
                ChoiceChip(
                  label: Text(t('purpose_$k')),
                  selected: _p.purpose == k,
                  onSelected: (on) => setState(() => _p.purpose = on ? k : ''),
                ),
            ],
          ),
        ),
        _Section(
          icon: Icons.emoji_events_outlined,
          title: t('prep_goal'),
          child: TextField(
            controller: _goal,
            minLines: 2,
            maxLines: 5,
            decoration: _input(hint: t('prep_goal_hint')),
          ),
        ),
        _Section(
          icon: Icons.place_outlined,
          title: t('prep_location'),
          child: TextField(
            controller: _location,
            decoration: _input(hint: t('prep_location_hint')),
          ),
        ),
        _Section(
          icon: Icons.lock_outline,
          title: t('prep_secrecy'),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final k in prepSecrecy)
                  ButtonSegment(
                    value: k,
                    label: Text(t('secrecy_${k.isEmpty ? 'none' : k}')),
                  ),
              ],
              selected: {_p.secrecy},
              onSelectionChanged: (v) => setState(() => _p.secrecy = v.first),
            ),
          ),
        ),
        Card.outlined(
          margin: const EdgeInsets.only(top: 4),
          child: SwitchListTile(
            secondary: const Icon(Icons.mic_none),
            title: Text(t('prep_consent')),
            subtitle: Text(t('prep_consent_hint')),
            value: _p.consent,
            onChanged: (v) => setState(() => _p.consent = v),
          ),
        ),
      ],
    );
  }

  // ── Participants ──────────────────────────────────────────────────────

  /// Parties shown folded (header and counts only).
  final _folded = <PrepParty>{};

  /// Text typed in the person search, lower case.
  String _query = '';

  bool _matches(PrepPerson x) =>
      _query.isEmpty ||
      x.name.toLowerCase().contains(_query) ||
      x.title.toLowerCase().contains(_query);

  Widget _people() {
    final theme = Theme.of(context);
    final parties = _p.parties;
    final many = _p.peopleCount > 8 || parties.length > 3;
    final shown = [
      for (final party in parties)
        if (_query.isEmpty ||
            party.name.toLowerCase().contains(_query) ||
            party.people.any(_matches))
          party,
    ];
    return _Page(
      children: [
        if (_rosters.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RosterPicker(
              rosters: _rosters,
              onPicked: (r) => _merge(r.parties, notify: true),
            ),
          ),
        if (parties.isEmpty)
          _Empty(icon: Icons.groups_outlined, text: t('prep_no_parties'))
        else ...[
          _Counter(
            icon: Icons.groups_outlined,
            text: t('prep_count')
                .replaceAll('{p}', '${_p.partyCount}')
                .replaceAll('{n}', '${_p.peopleCount}'),
            trailing: many
                ? TextButton(
                    onPressed: () => setState(() {
                      if (_folded.length == parties.length) {
                        _folded.clear();
                      } else {
                        _folded.addAll(parties);
                      }
                    }),
                    child: Text(
                      t(
                        _folded.length == parties.length
                            ? 'prep_expand_all'
                            : 'prep_collapse_all',
                      ),
                    ),
                  )
                : null,
          ),
          _sideTotals(),
          if (many)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                onChanged: (v) =>
                    setState(() => _query = v.trim().toLowerCase()),
                decoration: _input(hint: t('prep_find_person'))
                    .copyWith(prefixIcon: const Icon(Icons.search)),
              ),
            ),
        ],
        for (final party in shown) _partyCard(party),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (parties.isEmpty) ...[
              for (final side in ['ours', 'theirs'])
                OutlinedButton.icon(
                  icon: Icon(_sideIcon(side)),
                  label: Text(t('side_$side')),
                  onPressed: () => _addParty(side),
                ),
            ] else
              OutlinedButton.icon(
                icon: const Icon(Icons.add_business_outlined),
                label: Text(t('prep_add_party')),
                onPressed: () => _addParty(
                  parties.any((x) => x.side == 'theirs') ? 'other' : 'theirs',
                ),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.content_paste_go),
              label: Text(t('prep_paste')),
              onPressed: () => _paste(null),
            ),
            if ((widget.previous?.prep?.parties ?? const []).isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.history),
                label: Text(t('prep_people_from_prev')),
                onPressed: () =>
                    _merge(widget.previous!.prep!.parties, notify: true),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.bookmarks_outlined),
              label: Text(t('prep_people_from_saved')),
              onPressed: _peopleFromSaved,
            ),
          ],
        ),
        SizedBox(height: theme.useMaterial3 ? 8 : 0),
      ],
    );
  }

  /// Parties and people per side, e.g. "Bên mình 2 · 12 | Đối tác 3 · 9".
  Widget _sideTotals() {
    final theme = Theme.of(context);
    final chips = [
      for (final side in prepSides)
        if (_p.parties.any((x) => x.side == side))
          (
            side,
            _p.parties.where((x) => x.side == side).length,
            _p.parties
                .where((x) => x.side == side)
                .expand((x) => x.people)
                .where((x) => !x.isEmpty)
                .length,
          ),
    ];
    if (chips.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (side, parties, people) in chips)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _sideColor(side).withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_sideIcon(side), size: 16, color: _sideColor(side)),
                  const SizedBox(width: 6),
                  Text(
                    '${t('side_$side')}  ',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: _sideColor(side),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      t('prep_count')
                          .replaceAll('{p}', '$parties')
                          .replaceAll('{n}', '$people'),
                      style: theme.textTheme.labelMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Adds [parties] (copies): a party with the same name gets the people it
  /// does not have yet; others are added. Returns how many people were new.
  int _merge(List<PrepParty> parties, {bool notify = false}) {
    var newParties = 0, newPeople = 0;
    setState(() {
      for (final src in parties) {
        final key = src.name.trim().toLowerCase();
        var dst = key.isEmpty
            ? null
            : _p.parties
                  .where((x) => x.name.trim().toLowerCase() == key)
                  .firstOrNull;
        if (dst == null) {
          dst = PrepParty(name: src.name, side: src.side);
          _p.parties.add(dst);
          newParties++;
        }
        for (final person in src.people) {
          final n = person.name.trim().toLowerCase();
          if (n.isNotEmpty &&
              dst.people.any((x) => x.name.trim().toLowerCase() == n)) {
            continue;
          }
          dst.people.add(person.copy());
          newPeople++;
        }
      }
      if (_p.peopleCount > 8) {
        _folded.addAll(_p.parties.where((x) => !_folded.contains(x)));
      }
    });
    if (notify) {
      _messenger.showSnackBar(
        SnackBar(
          content: Text(
            t('prep_paste_added')
                .replaceAll('{p}', '$newParties')
                .replaceAll('{n}', '$newPeople'),
          ),
        ),
      );
    }
    return newPeople;
  }

  Future<void> _peopleFromSaved() async {
    final list = await PrepStore.instance.load();
    if (!mounted) return;
    final picked = await pickSavedPrep(context, [
      for (final p in list)
        if (p.parties.isNotEmpty) p,
    ]);
    if (picked == null || !mounted) return;
    _merge(picked.parties, notify: true);
  }

  /// Pastes a list of people (and parties) into [party], or into new
  /// parties when null.
  Future<void> _paste(PrepParty? party) async {
    final box = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          party == null ? t('prep_paste') : '${t('prep_paste')}: ${party.name}',
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_rosters.isNotEmpty) ...[
                  RosterPicker(
                    rosters: _rosters,
                    onPicked: (r) {
                      final have = box.text.trimRight();
                      box.text = [
                        if (have.isNotEmpty) have,
                        rosterText(r.parties),
                      ].join('\n');
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: box,
                  autofocus: _rosters.isEmpty,
                  minLines: 8,
                  maxLines: 14,
                  decoration: _input(hint: t('prep_paste_hint')),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('prep_add_person')),
          ),
        ],
      ),
    );
    final text = box.text;
    box.dispose();
    if (ok != true || !mounted) return;
    final into = party == null ? null : PrepParty(name: party.name);
    final parsed = parseRoster(
      text,
      side: _p.parties.any((x) => x.side == 'ours') ? 'theirs' : 'ours',
      into: into,
    );
    if (party != null) {
      // People without a party heading join this party.
      setState(() => party.people.addAll(into!.people));
      _merge(parsed);
      _messenger.showSnackBar(
        SnackBar(
          content: Text(
            t('prep_paste_added')
                .replaceAll('{p}', '${parsed.length}')
                .replaceAll(
                  '{n}',
                  '${into!.people.length + parsed.fold(0, (s, x) => s + x.people.length)}',
                ),
          ),
        ),
      );
    } else {
      _merge(parsed, notify: true);
    }
  }

  static IconData _sideIcon(String side) => switch (side) {
    'ours' => Icons.home_work_outlined,
    'theirs' => Icons.handshake_outlined,
    _ => Icons.domain_outlined,
  };

  Color _sideColor(String side) {
    final s = Theme.of(context).colorScheme;
    return switch (side) {
      'ours' => s.primary,
      'theirs' => s.tertiary,
      _ => s.secondary,
    };
  }

  Future<void> _addParty(String side) async {
    final party = PrepParty(side: side);
    if (await _editParty(party, isNew: true) && mounted) {
      setState(() => _p.parties.add(party));
    }
  }

  Widget _partyCard(PrepParty party) {
    final theme = Theme.of(context);
    final color = _sideColor(party.side);
    final people = [
      for (final x in party.people)
        if (_matches(x) || party.name.toLowerCase().contains(_query)) x,
    ];
    final count = party.people.where((x) => !x.isEmpty).length;
    final folded = _query.isEmpty && _folded.contains(party);
    final leaders = [
      for (final x in party.people)
        if (x.role == 'decider' || x.role == 'chair') x.name,
    ];
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                foregroundColor: color,
                child: Icon(_sideIcon(party.side)),
              ),
              title: Text(
                party.name.trim().isEmpty ? t('prep_party') : party.name,
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Row(
                children: [
                  Text(t('side_${party.side}')),
                  const SizedBox(width: 10),
                  Icon(
                    Icons.person_outline,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  Text(' $count'),
                  if (folded && leaders.isNotEmpty)
                    Flexible(
                      child: Text(
                        '  ·  ${leaders.join(', ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      switch (v) {
                        case 'edit':
                          if (await _editParty(party) && mounted) {
                            setState(() {});
                          }
                        case 'paste':
                          await _paste(party);
                        default:
                          final at = _p.parties.indexOf(party);
                          setState(() => _p.parties.remove(party));
                          _undoable(
                            party.name,
                            () => _p.parties.insert(at, party),
                          );
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(t('prep_edit'))),
                      PopupMenuItem(
                        value: 'paste',
                        child: Text(t('prep_paste')),
                      ),
                      PopupMenuItem(value: 'delete', child: Text(t('delete'))),
                    ],
                  ),
                  Icon(folded ? Icons.expand_more : Icons.expand_less),
                ],
              ),
              onTap: () => setState(() {
                if (!_folded.remove(party)) _folded.add(party);
              }),
            ),
            if (!folded) ...[
              if (people.isNotEmpty) const Divider(height: 1),
              if (_query.isEmpty && people.length > 1)
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) => setState(
                    () => party.people.insert(to, party.people.removeAt(from)),
                  ),
                  children: [
                    for (final (i, person) in party.people.indexed)
                      _personTile(party, person, dragIndex: i),
                  ],
                )
              else
                for (final person in people) _personTile(party, person),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: Text(t('prep_add_person')),
                      onPressed: () => _personDialog(party, null),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.content_paste_go),
                      label: Text(t('prep_paste')),
                      onPressed: () => _paste(party),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _personTile(PrepParty party, PrepPerson person, {int? dragIndex}) {
    final theme = Theme.of(context);
    final badge = person.role == 'member'
        ? null
        : _RoleBadge(role: person.role);
    return ListTile(
      key: ObjectKey(person),
      dense: true,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        child: Text(_initials(person.name), style: theme.textTheme.labelMedium),
      ),
      title: Text(
        person.name.isEmpty ? '—' : person.name,
        style: theme.textTheme.bodyLarge,
      ),
      subtitle: Text(
        [
          if (person.title.isNotEmpty) person.title,
          // Other roles show as a badge on the right.
          if (person.role == 'member') t('role_member'),
          if (person.lang.isNotEmpty)
            meetingLanguageOptions[person.lang] ?? person.lang,
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?badge,
          if (dragIndex != null)
            ReorderableDragStartListener(
              index: dragIndex,
              child: Tooltip(
                message: t('prep_drag'),
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(Icons.drag_indicator),
                ),
              ),
            )
          else if (badge != null)
            const SizedBox(width: 12),
        ],
      ),
      onTap: () => _personDialog(party, person),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.first.isEmpty) return '?';
    // Japanese and Chinese names: the first character of the family name.
    final first = parts.first.characters.first;
    if (parts.length == 1 || first.codeUnitAt(0) > 0x2E80) return first;
    return (first + parts.last.characters.first).toUpperCase();
  }

  Future<bool> _editParty(PrepParty party, {bool isNew = false}) async {
    final name = TextEditingController(text: party.name);
    var side = party.side;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(isNew ? t('prep_add_party') : t('prep_party')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: _input(
                    label: t('prep_party'),
                    hint: t('prep_party_hint'),
                  ),
                  onSubmitted: (_) => Navigator.pop(c, true),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      for (final k in prepSides)
                        ButtonSegment(value: k, label: Text(t('side_$k'))),
                    ],
                    selected: {side},
                    onSelectionChanged: (v) => set(() => side = v.first),
                  ),
                ),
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
      ),
    );
    if (ok == true) {
      party
        ..name = name.text.trim()
        ..side = side;
    }
    name.dispose();
    return ok == true;
  }

  /// Adds or edits a person. "Save & add next" keeps the dialog coming for
  /// the next person of the same party, for fast entry of long lists.
  Future<void> _personDialog(PrepParty party, PrepPerson? existing) async {
    PrepParty? next = party;
    var edit = existing;
    while (next != null && mounted) {
      next = await _personDialogOnce(next, edit);
      edit = null;
    }
  }

  /// One round of [_personDialog]; returns the party to add the next
  /// person to, or null when done.
  Future<PrepParty?> _personDialogOnce(
    PrepParty party,
    PrepPerson? existing,
  ) async {
    final p = existing?.copy() ?? PrepPerson();
    var target = party;
    final title = TextEditingController(text: p.title);
    final titleFocus = FocusNode();
    final langs = {'': t('prep_lang_any'), ...meetingLanguageOptions};
    final named = _p.parties.length > 1;
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(existing == null ? t('prep_add_person') : p.name),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _NameField(
                  initial: p.name,
                  options: _known,
                  label: t('prep_person_name'),
                  onChanged: (v) => p.name = v,
                  onSubmitted: titleFocus.requestFocus,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: title,
                  focusNode: titleFocus,
                  textInputAction: TextInputAction.done,
                  decoration: _input(label: t('prep_person_title')),
                  onSubmitted: (_) =>
                      Navigator.pop(c, existing == null ? 'next' : 'save'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: p.role,
                  isExpanded: true,
                  decoration: _input(label: t('prep_person_role')),
                  items: [
                    for (final r in prepRoles)
                      DropdownMenuItem(value: r, child: Text(t('role_$r'))),
                  ],
                  onChanged: (v) => set(() => p.role = v ?? 'member'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: langs.containsKey(p.lang) ? p.lang : '',
                  isExpanded: true,
                  decoration: _input(label: t('prep_person_lang')),
                  items: [
                    for (final e in langs.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() => p.lang = v ?? ''),
                ),
                if (named) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PrepParty>(
                    initialValue: target,
                    isExpanded: true,
                    decoration: _input(label: t('prep_party')),
                    items: [
                      for (final x in _p.parties)
                        DropdownMenuItem(
                          value: x,
                          child: Text(
                            x.name.trim().isEmpty ? t('prep_party') : x.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => set(() => target = v ?? target),
                  ),
                ],
              ],
            ),
          ),
          actionsOverflowButtonSpacing: 4,
          actions: [
            if (existing != null)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(c).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(c, 'delete'),
                child: Text(t('delete')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('cancel')),
            ),
            if (existing == null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'next'),
                child: Text(t('prep_save_next')),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'save'),
              child: Text(t('save')),
            ),
          ],
        ),
      ),
    );
    p
      ..name = p.name.trim()
      ..title = title.text.trim();
    title.dispose();
    titleFocus.dispose();
    if (!mounted) return null;
    if (result == 'delete' && existing != null) {
      final at = party.people.indexOf(existing);
      setState(() => party.people.remove(existing));
      _undoable(existing.name, () => party.people.insert(at, existing));
      return null;
    }
    if ((result != 'save' && result != 'next') || p.isEmpty) return null;
    setState(() {
      if (existing == null) {
        target.people.add(p);
      } else if (identical(target, party)) {
        party.people[party.people.indexOf(existing)] = p;
      } else {
        party.people.remove(existing);
        target.people.add(p);
      }
      _folded.remove(target);
    });
    if (result == 'next') {
      _toast(t('prep_added_one').replaceAll('{x}', p.name));
      return target;
    }
    return null;
  }

  void _toast(String text, {SnackBarAction? action}) {
    final m = _messenger..hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        content: Text(text),
        action: action,
        duration: Duration(seconds: action == null ? 2 : 6),
      ),
    );
  }

  /// Says that [what] was removed, with Undo running [restore].
  void _undoable(String what, VoidCallback restore) => _toast(
    t('prep_removed').replaceAll('{x}', what.trim().isEmpty ? '—' : what),
    action: SnackBarAction(
      label: t('undo'),
      onPressed: () {
        if (mounted) setState(restore);
      },
    ),
  );

  // ── Agenda ────────────────────────────────────────────────────────────

  Widget _agenda() {
    final items = _p.agenda;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          buildDefaultDragHandles: false,
          header: items.isEmpty
              ? _Empty(
                  icon: Icons.format_list_numbered,
                  text: t('prep_no_agenda'),
                )
              : _Counter(
                  icon: Icons.schedule,
                  text: t('prep_agenda_count')
                      .replaceAll('{n}', '${_p.agendaItems.length}')
                      .replaceAll('{m}', '${_p.plannedMinutes}'),
                ),
          footer: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Center(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.playlist_add),
                label: Text(t('prep_add_item')),
                onPressed: () => _itemDialog(null),
              ),
            ),
          ),
          itemCount: items.length,
          onReorderItem: (from, to) =>
              setState(() => items.insert(to, items.removeAt(from))),
          itemBuilder: (_, i) => _agendaTile(i, items[i]),
        ),
      ),
    );
  }

  Widget _agendaTile(int i, AgendaItem a) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kindColor = switch (a.kind) {
      'decide' => scheme.error,
      'report' => scheme.secondary,
      _ => scheme.primary,
    };
    return Card.outlined(
      key: ObjectKey(a),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Text('${i + 1}', style: theme.textTheme.labelLarge),
        ),
        title: Text(a.title),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Tag(text: t('kind_${a.kind}'), color: kindColor),
              if (a.owner.isNotEmpty)
                Text(a.owner, style: theme.textTheme.bodySmall),
              if (a.minutes > 0)
                Text(
                  '${a.minutes}′',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        trailing: ReorderableDragStartListener(
          index: i,
          child: const Icon(Icons.drag_indicator),
        ),
        onTap: () => _itemDialog(a),
      ),
    );
  }

  Future<void> _itemDialog(AgendaItem? existing) async {
    final a = existing == null
        ? AgendaItem()
        : AgendaItem.fromJson(existing.toJson());
    final title = TextEditingController(text: a.title);
    final minutes = TextEditingController(
      text: a.minutes > 0 ? '${a.minutes}' : '',
    );
    final names = {
      for (final p in _p.people)
        if (p.name.isNotEmpty) p.name,
      ..._known,
    }.toList();
    final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(existing == null ? t('prep_add_item') : t('prep_edit')),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    autofocus: true,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.done,
                    decoration: _input(label: t('prep_item_title')),
                    onChanged: (_) => set(() {}),
                    onSubmitted: (_) {
                      if (title.text.trim().isNotEmpty) {
                        Navigator.pop(c, 'save');
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        for (final k in agendaKinds)
                          ButtonSegment(value: k, label: Text(t('kind_$k'))),
                      ],
                      selected: {a.kind},
                      onSelectionChanged: (v) => set(() => a.kind = v.first),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: _NameField(
                          initial: a.owner,
                          options: names,
                          label: t('prep_item_owner'),
                          onChanged: (v) => a.owner = v,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: minutes,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          decoration: _input(label: t('prep_item_minutes')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'delete'),
                child: Text(t('delete')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: title.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(c, 'save'),
              child: Text(t('save')),
            ),
          ],
        ),
      ),
    );
    a
      ..title = title.text.trim()
      ..owner = a.owner.trim()
      ..minutes = int.tryParse(minutes.text.trim()) ?? 0;
    title.dispose();
    minutes.dispose();
    if (!mounted) return;
    setState(() {
      if (result == 'delete' && existing != null) {
        final at = _p.agenda.indexOf(existing);
        _p.agenda.remove(existing);
        _undoable(existing.title, () => _p.agenda.insert(at, existing));
      } else if (result == 'save' && a.title.isNotEmpty) {
        if (existing == null) {
          _p.agenda.add(a);
        } else {
          _p.agenda[_p.agenda.indexOf(existing)] = a;
        }
      }
    });
  }

  // ── Materials ─────────────────────────────────────────────────────────

  /// Reading picked documents: shows a progress bar.
  bool _reading = false;

  /// Adds the text of documents picked on the device or from Google Drive
  /// (the system picker lists Drive on Android; on Windows its folder) to
  /// the materials, each under its file name.
  Future<void> _uploadDocs() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: docExtensions,
    );
    if (files.isEmpty || !mounted) return;
    setState(() => _reading = true);
    final added = <String>[], failed = <String>[];
    var reason = 'unreadable';
    try {
      for (final f in files) {
        final path = f.path;
        if (path == null) {
          failed.add(f.name);
          continue;
        }
        try {
          final text = await extractDocText(path, name: f.name);
          final have = _materials.text.trimRight();
          _materials.text = [
            if (have.isNotEmpty) '$have\n',
            '── ${f.name} ──',
            text,
          ].join('\n');
          added.add(f.name);
        } on DocTextException catch (e) {
          failed.add(f.name);
          reason = e.reason;
        }
      }
    } finally {
      if (isAndroid) {
        try {
          await FilePicker.clearTemporaryFiles();
        } catch (_) {}
      }
      if (mounted) setState(() => _reading = false);
    }
    if (!mounted) return;
    final msg = [
      if (added.isNotEmpty) t('doc_added').replaceAll('{n}', '${added.length}'),
      if (failed.isNotEmpty)
        t('doc_failed_$reason').replaceAll('{x}', failed.join(', ')),
    ].join(' ');
    _messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _materialsTab() {
    return _Page(
      children: [
        _Section(
          icon: Icons.description_outlined,
          title: t('prep_materials'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.upload_file),
                label: Text(t('doc_upload')),
                onPressed: _reading ? null : _uploadDocs,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                child: Text(
                  t('doc_upload_hint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (_reading)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: LinearProgressIndicator(),
                ),
              TextField(
                controller: _materials,
                minLines: 5,
                maxLines: 16,
                decoration: _input(hint: t('prep_materials_hint')),
              ),
            ],
          ),
        ),
        _Section(
          icon: Icons.assignment_late_outlined,
          title: t('prep_carry'),
          action: widget.previous == null
              ? null
              : TextButton.icon(
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(t('prep_carry_pull')),
                  onPressed: _pullCarryOver,
                ),
          child: TextField(
            controller: _carry,
            minLines: 2,
            maxLines: 8,
            decoration: _input(hint: t('prep_carry_hint')),
          ),
        ),
        _Section(
          icon: Icons.spellcheck,
          title: t('prep_terms'),
          child: TextField(
            controller: _terms,
            minLines: 2,
            maxLines: 8,
            decoration: _input(hint: t('prep_terms_hint')),
          ),
        ),
      ],
    );
  }
}

InputDecoration _input({String? label, String? hint}) => InputDecoration(
  labelText: label,
  hintText: hint,
  border: const OutlineInputBorder(),
  isDense: true,
);

/// Lets the user pick a saved preparation. Returns a copy, or null.
Future<MeetingPrep?> pickSavedPrep(
  BuildContext context,
  List<MeetingPrep> list,
) => showDialog<MeetingPrep>(
  context: context,
  builder: (c) => SimpleDialog(
    title: Text(t('prep_open_saved')),
    children: [
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Text(t('prep_no_saved')),
        ),
      for (final p in list)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, p.copy()),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_note_outlined),
            title: Text(p.name.isEmpty ? t('prep_title') : p.name),
            subtitle: Text(
              prepSummary(
                MeetingPrep.fromJson(p.toJson()..remove('name')),
                empty: '—',
              ),
            ),
          ),
        ),
    ],
  ),
);

/// A scrolling tab page, centred and not too wide on tablets and computers.
class _Page extends StatelessWidget {
  const _Page({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    required this.child,
    this.action,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ?action,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.icon, required this.text, this.trailing});
  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
    ),
  );
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.role});
  final String role;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Tag(
      text: t('role_$role'),
      color: role == 'decider' || role == 'chair'
          ? scheme.primary
          : scheme.secondary,
    );
  }
}

/// A name box that suggests known names as the user types.
class _NameField extends StatelessWidget {
  const _NameField({
    required this.initial,
    required this.options,
    required this.label,
    required this.onChanged,
    this.onSubmitted,
  });

  final String initial;
  final VoidCallback? onSubmitted;
  final List<String> options;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Autocomplete<String>(
    initialValue: TextEditingValue(text: initial),
    optionsBuilder: (v) {
      final q = v.text.trim().toLowerCase();
      if (q.isEmpty) return const Iterable<String>.empty();
      return options.where((o) => o.toLowerCase().contains(q)).take(8);
    },
    onSelected: onChanged,
    fieldViewBuilder: (_, controller, focus, onSubmit) => TextField(
      controller: controller,
      focusNode: focus,
      autofocus: initial.isEmpty,
      decoration: _input(label: label),
      textInputAction: onSubmitted == null
          ? TextInputAction.done
          : TextInputAction.next,
      onChanged: onChanged,
      onSubmitted: (_) {
        onSubmit();
        onSubmitted?.call();
      },
    ),
  );
}

/// A drop-down of people lists from earlier meetings and saved
/// preparations ("Dùng lại danh sách người họp"), newest first; typing
/// filters it. [onPicked] gets the list chosen.
class RosterPicker extends StatefulWidget {
  const RosterPicker({
    super.key,
    required this.rosters,
    required this.onPicked,
  });

  final List<PastRoster> rosters;
  final void Function(PastRoster) onPicked;

  @override
  State<RosterPicker> createState() => _RosterPickerState();
}

class _RosterPickerState extends State<RosterPicker> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static String _label(PastRoster r) {
    final name = r.label.startsWith('#')
        ? r.label.substring(1).trim()
        : r.label.trim();
    final d = r.at;
    return [
      if (name.isNotEmpty) name,
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}',
      t('roster_people').replaceAll('{n}', '${r.count}'),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => DropdownMenu<PastRoster>(
      controller: _text,
      width: box.maxWidth,
      enableFilter: true,
      requestFocusOnTap: true,
      menuHeight: 320,
      leadingIcon: const Icon(Icons.history),
      label: Text(t('roster_reuse')),
      helperText: t('roster_reuse_hint'),
      dropdownMenuEntries: [
        for (final r in widget.rosters)
          DropdownMenuEntry(
            value: r,
            label: _label(r),
            labelWidget: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                _label(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                r.names.take(6).join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
      onSelected: (r) {
        if (r == null) return;
        widget.onPicked(r);
        _text.clear();
        FocusScope.of(context).unfocus();
      },
    ),
  );
}
