/// Tells the user about each meeting set for a time (hẹn giờ họp). On
/// Android and Windows the system shows a notification, also when the app is
/// closed; on a computer the open app shows the meeting as well. Everything
/// stays on the device.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../l10n.dart';
import '../models.dart';
import '../platform.dart';
import '../screens/upcoming_card.dart' show whenLabel;
import 'notify.dart';
import 'prep_store.dart';
import 'upcoming.dart';

typedef MeetingAlarm = ({MeetingPrep prep, DateTime at});

/// How long after the start a reminder that could not be shown on time (the
/// phone was off) is still worth showing.
const alarmLate = Duration(minutes: 30);

/// When to tell about the meeting [p]; null when never. One saved too late
/// for the chosen reminder is told about at its start.
DateTime? alarmTime(MeetingPrep p) {
  final start = p.startAt;
  if (start == null || p.used || p.remind < 0) return null;
  final at = start.subtract(Duration(minutes: p.remind));
  final saved = p.updatedAt;
  return saved != null && !at.isAfter(saved) ? start : at;
}

/// The reminders still to come at [now], soonest first.
List<MeetingAlarm> planAlarms(
  Iterable<MeetingPrep> preps,
  DateTime now, {
  int max = 50,
}) {
  final out = <MeetingAlarm>[
    for (final p in preps)
      if (alarmTime(p) case final at? when at.isAfter(now)) (prep: p, at: at),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return out.take(max).toList();
}

class MeetingAlarms with WidgetsBindingObserver {
  MeetingAlarms._();
  static final instance = MeetingAlarms._();

  static const _ch = MethodChannel('meetnote/alarms');
  static const _windows = MethodChannel('meetnote/notify');

  /// Whether Windows holds the reminders: it makes the sound then.
  bool _planned = false;

  /// What the last plan was, so the same is not handed over again.
  String _plan = '';

  /// The prepared meeting to record now; the home page takes it from here.
  final toRecord = ValueNotifier<MeetingPrep?>(null);

  /// A meeting's reminder comes up while the app is open on a computer.
  void Function(MeetingPrep p)? onDue;

  bool _attached = false;
  Future<void> _queue = Future.value();
  DateTime _seen = DateTime.now();

  Future<void> attach() async {
    if (_attached || !(isAndroid || isDesktop)) return;
    _attached = true;
    await PrepStore.instance.load();
    if (isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      PrepStore.instance.addListener(refresh);
      await refresh();
    } else {
      _seen = DateTime.now();
      if (Platform.isWindows) {
        PrepStore.instance.addListener(refresh);
        unawaited(refresh());
      }
      // For as long as the app is open.
      Timer.periodic(const Duration(seconds: 20), (_) => tick(DateTime.now()));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  /// Shows the reminders that came up since the last look, on a computer.
  @visibleForTesting
  void tick(DateTime now) {
    final due = [
      for (final a in planAlarms(PrepStore.instance.preps, _seen))
        if (!a.at.isAfter(now) && now.isBefore(a.prep.startAt!.add(alarmLate)))
          a.prep,
    ];
    _seen = now;
    for (final p in due) {
      if (!_planned) SystemSound.play(SystemSoundType.alert);
      onDue?.call(p);
    }
  }

  /// Hands the phone the whole plan again, one at a time.
  Future<void> refresh() => _queue = _queue.then((_) => _refresh());

  Future<void> _refresh() async {
    if (Platform.isWindows) return _refreshWindows();
    if (!isAndroid) return;
    try {
      final now = DateTime.now();
      final preps = PrepStore.instance.preps;
      await _ch.invokeMethod<void>('plan', {
        'channel': t('alarm_channel'),
        // A reminder on the screen stays only while its meeting does.
        'live': [
          for (final p in upcomingPreps(preps, now))
            if (p.remind >= 0) _tag(p),
        ],
        'items': [
          for (final a in planAlarms(preps, now))
            {
              'id': a.prep.id,
              'tag': _tag(a.prep),
              'at': a.at.millisecondsSinceEpoch,
              'until': a.prep.startAt!.add(alarmLate).millisecondsSinceEpoch,
              'title': a.prep.name.isEmpty ? t('prep_title') : a.prep.name,
              'text': '${whenLabel(a.prep.startAt!, a.at)}. ${t('alarm_open')}',
              // On a locked screen: no meeting name.
              'hidden':
                  '${t('upcoming_title')}: ${whenLabel(a.prep.startAt!, a.at)}',
              if (isDue(a.prep, a.at)) 'record': t('upcoming_start'),
            },
        ],
      });
    } catch (e) {
      debugPrint('meeting alarms: $e');
    }
  }

  Future<void> _refreshWindows() async {
    try {
      final items = windowsPlan(PrepStore.instance.preps, DateTime.now());
      if (_planned && '$items' == _plan) return;
      await _windows.invokeMethod<void>('plan', items);
      _plan = '$items';
      _planned = true;
    } catch (e) {
      _planned = false;
      debugPrint('meeting alarms: $e');
    }
  }

  /// The reminders as the Windows app takes them (windows/runner/toasts.h).
  @visibleForTesting
  static List<Map<String, Object>> windowsPlan(
    Iterable<MeetingPrep> preps,
    DateTime now,
  ) => [
    for (final a in planAlarms(preps, now))
      {
        'at': a.at.millisecondsSinceEpoch,
        'until': a.prep.startAt!.add(alarmLate).millisecondsSinceEpoch,
        'title': a.prep.name.isEmpty ? t('prep_title') : a.prep.name,
        'text': whenLabel(a.prep.startAt!, a.at),
        'link': Notify.link('prep', a.prep.id),
        if (isDue(a.prep, a.at)) ...{
          'button': t('upcoming_start'),
          'buttonLink': Notify.link('prepRecord', a.prep.id),
        },
      },
  ];

  /// The same meeting moved to another time is another reminder.
  static String _tag(MeetingPrep p) =>
      '${p.id}@${p.startAt!.millisecondsSinceEpoch}';

  /// Whether notifications may be shown, asking once if need be.
  Future<bool> allowed() async {
    if (Platform.isWindows) {
      try {
        return await _windows.invokeMethod<bool>('allowed') ?? true;
      } catch (_) {
        return true;
      }
    }
    if (!isAndroid) return true;
    try {
      if (await FlutterForegroundTask.checkNotificationPermission() ==
          NotificationPermission.granted) {
        return true;
      }
      return await FlutterForegroundTask.requestNotificationPermission() ==
          NotificationPermission.granted;
    } catch (e) {
      debugPrint('notification permission: $e');
      return true;
    }
  }

  /// Whether Android shows the reminders to the minute. Without it they
  /// can come some minutes late.
  Future<bool> exact() async {
    if (!isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('exact') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens Android's page where the user allows it.
  Future<void> askExact() async {
    try {
      await _ch.invokeMethod<void>('askExact');
    } catch (e) {
      debugPrint('exact alarms: $e');
    }
  }
}
