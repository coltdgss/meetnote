import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../meeting_filter.dart';
import '../models.dart';
import '../projects.dart';
import '../search.dart';
import '../settings.dart';
import 'record_setup.dart' show meetingLangName;
import 'widgets.dart' show DragRow;

/// Height of [MeetingFilterBar].
const meetingFilterBarHeight = 48.0;

/// "Tháng 12/2026" / "2026年12月": the header over a month of meetings.
String monthLabel(DateTime d) {
  final l = d.toLocal();
  return t('month_header')
      .replaceAll('{m}', '${l.month}')
      .replaceAll('{y}', '${l.year}');
}

/// One row of chips to narrow and order a meeting list. Each chip opens a
/// short list of choices; a chip that narrows the list is highlighted.
class MeetingFilterBar extends StatelessWidget {
  const MeetingFilterBar({
    super.key,
    required this.filter,
    required this.meetings,
    required this.onChanged,
    this.showProject = false,
    this.sorts = MeetingSort.values,
  });

  final MeetingFilter filter;

  /// All meetings, for the people and languages to offer.
  final List<Meeting> meetings;
  final VoidCallback onChanged;

  /// Offer the project chip (the home screen picks projects in its drawer).
  final bool showProject;

  /// The orders offered.
  final List<MeetingSort> sorts;

  Future<T?> _choose<T>(
    BuildContext context,
    String title,
    Map<T, String> options,
    T current,
  ) => showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(c).height * .7,
        ),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title, style: Theme.of(c).textTheme.titleMedium),
            ),
            for (final e in options.entries)
              ListTile(
                title: Text(e.value),
                trailing: e.key == current ? const Icon(Icons.check) : null,
                selected: e.key == current,
                onTap: () => Navigator.pop(c, e.key),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _sort(BuildContext context) async {
    final v = await _choose(context, t('filter_sort'), {
      for (final s in sorts) s: t('sort_${s.name}'),
    }, filter.sort);
    if (v == null) return;
    filter.sort = v;
    onChanged();
  }

  Future<void> _period(BuildContext context) async {
    final v = await _choose(context, t('filter_time'), {
      for (final p in MeetingPeriod.values) p: _periodLabel(p),
    }, filter.period);
    if (v == null) return;
    filter.period = v;
    onChanged();
  }

  Future<void> _status(BuildContext context) async {
    final v = await _choose(context, t('filter_status'), {
      for (final s in StatusFilter.values) s: t('fstatus_${s.name}'),
    }, filter.status);
    if (v == null) return;
    filter.status = v;
    onChanged();
  }

  Future<void> _lang(BuildContext context) async {
    final def = Settings.instance.meetingLang;
    final used = {for (final m in meetings) m.meetingLang ?? def};
    final v = await _choose<String>(context, t('filter_lang'), {
      '*': t('lang_all'),
      for (final c in used) c: meetingLangName(c),
    }, filter.lang ?? '*');
    if (v == null) return;
    filter.lang = v == '*' ? null : v;
    onChanged();
  }

  Future<void> _project(BuildContext context) async {
    final tree = ProjectStore.instance.tree;
    List<String> walk(String? parent) => [
      for (final p in tree.children(parent)) ...[p.id, ...walk(p.id)],
    ];
    final v = await _choose<String>(context, t('filter_project'), {
      '*': t('project_any'),
      unfiledProject: t('project_none'),
      for (final id in walk(null)) id: tree.pathLabel(id),
    }, filter.project ?? '*');
    if (v == null) return;
    filter.project = v == '*' ? null : v;
    onChanged();
  }

  Future<void> _people(BuildContext context) async {
    final v = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) =>
          _PeopleSheet(people: peopleIn(meetings), picked: filter.people),
    );
    if (v == null) return;
    filter.people = v;
    onChanged();
  }

  String _periodLabel(MeetingPeriod p) => p == MeetingPeriod.all
      ? t('time_all')
      : t('time_days').replaceAll('{n}', '${periodDays[p]}');

  @override
  Widget build(BuildContext context) {
    final f = filter;
    Widget chip(
      String key,
      String label,
      bool on,
      Future<void> Function(BuildContext) open,
    ) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        key: ValueKey('filter_$key'),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(label, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
        selected: on,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => open(context),
      ),
    );
    final tree = ProjectStore.instance.tree;
    return SizedBox(
      height: meetingFilterBarHeight,
      child: DragRow(
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(vertical: 6),
          children: [
            chip('sort', t('sort_${f.sort.name}'), false, _sort),
            chip(
              'time',
              f.period == MeetingPeriod.all
                  ? t('filter_time')
                  : _periodLabel(f.period),
              f.period != MeetingPeriod.all,
              _period,
            ),
            chip(
              'status',
              f.status == StatusFilter.all
                  ? t('filter_status')
                  : t('fstatus_${f.status.name}'),
              f.status != StatusFilter.all,
              _status,
            ),
            chip(
              'people',
              switch (f.people.length) {
                0 => t('filter_people'),
                1 => f.people.first,
                final n => t('people_n').replaceAll('{n}', '$n'),
              },
              f.people.isNotEmpty,
              _people,
            ),
            chip(
              'lang',
              f.lang == null ? t('filter_lang') : meetingLangName(f.lang),
              f.lang != null,
              _lang,
            ),
            if (showProject)
              chip(
                'project',
                switch (f.project) {
                  null => t('filter_project'),
                  unfiledProject => t('project_none'),
                  final id => tree.get(id)?.name ?? t('filter_project'),
                },
                f.project != null,
                _project,
              ),
            if (f.active > 0)
              ActionChip(
                key: const ValueKey('filter_clear'),
                avatar: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: Text(t('filter_clear')),
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  f.clear();
                  onChanged();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Ticks several people, with a search box for long lists.
class _PeopleSheet extends StatefulWidget {
  const _PeopleSheet({required this.people, required this.picked});
  final List<String> people;
  final Set<String> picked;

  @override
  State<_PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends State<_PeopleSheet> {
  late final Set<String> _picked = {...widget.picked};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = foldText(_q.trim());
    final shown = [
      for (final p in widget.people)
        if (q.isEmpty || foldText(p).contains(q)) p,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  t('filter_people'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (widget.people.length > 8)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: t('search'),
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
              if (widget.people.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('people_none')),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in shown)
                      CheckboxListTile(
                        value: _picked.contains(p),
                        title: Text(p),
                        onChanged: (v) => setState(
                          () => v == true ? _picked.add(p) : _picked.remove(p),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(_picked.clear),
                      child: Text(t('people_all')),
                    ),
                    const Spacer(),
                    FilledButton(
                      key: const ValueKey('people_done'),
                      onPressed: () => Navigator.pop(context, _picked),
                      child: Text(t('ok')),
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
