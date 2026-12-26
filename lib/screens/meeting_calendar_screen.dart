/// The meeting calendar (lịch họp): a month at a glance, and the chosen
/// day's meetings: recorded ones, ones set for a time, and the events of
/// the user's own calendar.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/calendar.dart';
import '../services/meeting_alarms.dart';
import '../services/month_calendar.dart';
import '../services/pipeline.dart';
import '../services/prep_store.dart';
import '../services/upcoming.dart';
import '../settings.dart';
import '../storage.dart';
import 'meeting_screen.dart';
import 'schedule_screen.dart';
import 'widgets.dart';

class MeetingCalendarScreen extends StatefulWidget {
  const MeetingCalendarScreen({super.key});

  @override
  State<MeetingCalendarScreen> createState() => _MeetingCalendarScreenState();
}

class _MeetingCalendarScreenState extends State<MeetingCalendarScreen> {
  final _preps = PrepStore.instance;
  late DateTime _day = dayOf(DateTime.now());
  late DateTime _month = DateTime(_day.year, _day.month);
  List<Meeting> _meetings = [];
  List<CalendarEvent> _events = [];

  /// The user's calendar may be read; null until known.
  bool? _linked;

  @override
  void initState() {
    super.initState();
    _preps.addListener(_changed);
    Pipeline.instance.addListener(_loadMeetings);
    unawaited(_preps.load().then((_) => _changed()));
    unawaited(_loadMeetings());
    unawaited(_loadEvents());
  }

  @override
  void dispose() {
    _preps.removeListener(_changed);
    Pipeline.instance.removeListener(_loadMeetings);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMeetings() async {
    try {
      final list = await MeetingStore.instance.list();
      if (mounted) setState(() => _meetings = list);
    } catch (e) {
      debugPrint('calendar meetings: $e');
    }
  }

  /// The user's calendar for the month shown, when it is linked.
  Future<void> _loadEvents() async {
    final cal = CalendarService.instance;
    final month = _month;
    var linked = false;
    var events = const <CalendarEvent>[];
    try {
      linked = Settings.instance.calendarLink && await cal.ready();
      if (linked) {
        events = await cal.events(
          DateTime(month.year, month.month, -6),
          DateTime(month.year, month.month + 1, 8),
        );
      }
    } catch (e) {
      debugPrint('calendar events: $e');
    }
    // Another month was opened meanwhile: its own events are on the way.
    if (!mounted || month != _month) return;
    setState(() {
      _linked = linked;
      _events = events;
    });
  }

  Future<void> _link() async {
    try {
      if (!await CalendarService.instance.connect()) return;
      await Settings.instance.setBool('calendarLink', true);
      await _loadEvents();
    } catch (e) {
      debugPrint('calendar link: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('sched_calendar_failed'))));
    }
  }

  void _show(DateTime day) {
    final month = DateTime(day.year, day.month);
    final moved = month != _month;
    setState(() {
      _day = dayOf(day);
      _month = month;
      if (moved) _events = [];
    });
    if (moved) unawaited(_loadEvents());
  }

  /// Another month, on today when it is this one, else on its first day.
  void _turn(int months) {
    final to = DateTime(_month.year, _month.month + months);
    final now = DateTime.now();
    _show(to.year == now.year && to.month == now.month ? now : to);
  }

  Future<void> _openMeeting(Meeting m) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MeetingScreen(meetingId: m.id)));
    await _loadMeetings();
  }

  @override
  Widget build(BuildContext context) {
    final items = itemsByDay(
      meetings: _meetings,
      preps: _preps.preps,
      events: _events,
    );
    final today = dayOf(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        title: Text(t('cal_title')),
        actions: [
          if (_day != today)
            TextButton(
              key: const ValueKey('cal_today'),
              onPressed: () => _show(today),
              child: Text(t('cal_today')),
            ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('cal_add'),
        icon: const Icon(Icons.alarm_add),
        label: Text(t('cal_add')),
        onPressed: () => showScheduleMeeting(context, day: _day),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final month = _MonthView(
            month: _month,
            selected: _day,
            items: items,
            onDay: _show,
            onTurn: _turn,
          );
          final day = _dayList(items[_day] ?? const []);
          if (box.maxWidth < 720) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
              children: [month, const Divider(height: 24), ...day],
            );
          }
          return Readable(
            maxWidth: 1100,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    child: month,
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    children: day,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _dayList(List<CalendarItem> items) {
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(
          MaterialLocalizations.of(context).formatFullDate(_day),
          style: theme.textTheme.titleSmall,
        ),
      ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
          child: Text(
            t('cal_empty'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final i in items) _tile(i),
      if (_linked == false)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('cal_link'),
            icon: const Icon(Icons.event),
            label: Text(t('cal_show_phone')),
            onPressed: _link,
          ),
        ),
    ];
  }

  Widget _tile(CalendarItem i) {
    final now = DateTime.now();
    final IconData icon;
    final String title, about;
    VoidCallback? onTap;
    Widget? trailing;
    if (i.meeting case final m?) {
      icon = Icons.mic_none;
      title = displayTitle(m);
      about = [
        t('cal_recorded'),
        if (m.durationSec > 0) fmtTime(m.durationSec),
      ].join(' · ');
      onTap = () => _openMeeting(m);
    } else if (i.prep case final p?) {
      icon = p.remind < 0 ? Icons.event_available : Icons.alarm;
      title = p.name.isEmpty ? t('prep_title') : p.name;
      about = p.endAt!.add(dueLate).isBefore(now)
          ? t('cal_missed')
          : [
              t('cal_planned'),
              if (p.remind >= 0)
                '${t('alarm_label')}: ${remindLabel(p.remind)}',
            ].join(' · ');
      onTap = () => showScheduleMeeting(context, initial: p);
      if (isDue(p, now)) {
        trailing = IconButton.filled(
          tooltip: t('upcoming_start'),
          icon: const Icon(Icons.fiber_manual_record),
          onPressed: () => MeetingAlarms.instance.toRecord.value = p,
        );
      }
    } else {
      final e = i.event!;
      icon = Icons.event;
      title = e.title;
      about = [
        t('cal_phone'),
        if (e.location.isNotEmpty) e.location,
      ].join(' · ');
      if (!e.allDay && e.end.isAfter(now)) {
        void plan() => showScheduleMeeting(context, event: e);
        onTap = plan;
        trailing = IconButton(
          tooltip: t('cal_add'),
          icon: const Icon(Icons.alarm_add),
          onPressed: plan,
        );
      }
    }
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: _colorOf(i, Theme.of(context).colorScheme)),
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${i.event?.allDay == true ? t('cal_all_day') : fmtClock(i.at)}'
          ' · $about',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

Color _colorOf(CalendarItem i, ColorScheme s) => i.prep != null
    ? s.primary
    : i.meeting != null
    ? s.tertiary
    : s.outline;

class _MonthView extends StatelessWidget {
  const _MonthView({
    required this.month,
    required this.selected,
    required this.items,
    required this.onDay,
    required this.onTurn,
  });

  final DateTime month;
  final DateTime selected;
  final Map<DateTime, List<CalendarItem>> items;
  final void Function(DateTime day) onDay;
  final void Function(int months) onTurn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    final firstWeekday = loc.firstDayOfWeekIndex;
    final days = monthGrid(month, firstWeekday: firstWeekday);
    Widget legend(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Dot(color),
        const SizedBox(width: 6),
        Text(text, style: theme.textTheme.bodySmall),
      ],
    );
    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 200) onTurn(v < 0 ? 1 : -1);
      },
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('cal_prev'),
                tooltip: t('cal_prev'),
                icon: const Icon(Icons.chevron_left),
                onPressed: () => onTurn(-1),
              ),
              Expanded(
                child: Text(
                  loc.formatMonthYear(month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const ValueKey('cal_next'),
                tooltip: t('cal_next'),
                icon: const Icon(Icons.chevron_right),
                onPressed: () => onTurn(1),
              ),
            ],
          ),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    loc.narrowWeekdays[(firstWeekday + i) % 7],
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var w = 0; w < days.length; w += 7)
            Row(
              children: [
                for (final d in days.sublist(w, w + 7))
                  Expanded(child: _cell(d, theme, loc)),
              ],
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              legend(scheme.primary, t('cal_planned')),
              legend(scheme.tertiary, t('cal_recorded')),
              if (items.values.any((l) => l.any((i) => i.event != null)))
                legend(scheme.outline, t('cal_phone')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(DateTime d, ThemeData theme, MaterialLocalizations loc) {
    final scheme = theme.colorScheme;
    final on = d == selected;
    final today = d == dayOf(DateTime.now());
    final list = items[d] ?? const <CalendarItem>[];
    // One dot for each kind of meeting that day.
    final dots = {for (final i in list) _colorOf(i, scheme)};
    final color = on
        ? scheme.onPrimary
        : d.month != month.month
        ? scheme.onSurface.withValues(alpha: 0.38)
        : today
        ? scheme.primary
        : scheme.onSurface;
    return Semantics(
      button: true,
      selected: on,
      label: [
        loc.formatFullDate(d),
        if (list.isNotEmpty) '${t('meetings')}: ${list.length}',
      ].join(', '),
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('cal_${d.year}-${d.month}-${d.day}'),
        onTap: () => onDay(d),
        radius: 26,
        child: SizedBox(
          height: 50,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? scheme.primary : null,
                  border: today && !on
                      ? Border.all(color: scheme.primary)
                      : null,
                ),
                child: Text(
                  '${d.day}',
                  textScaler: TextScaler.noScaling,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: today ? FontWeight.bold : null,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [for (final c in dots) _Dot(c)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
