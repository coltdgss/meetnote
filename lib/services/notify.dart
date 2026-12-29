import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../l10n.dart';
import '../platform.dart';

/// Notifications that a meeting is ready or failed, outside the ongoing
/// "processing" notification. Tapping one opens that meeting.
class Notify {
  static const _ch = MethodChannel('meetnote/notify');
  static int _next = 1000;

  /// Called with a meeting id when a notification is tapped; [share] when
  /// its Share button was pressed.
  static void Function(String meetingId, {bool share})? onOpen;

  /// Called with a prepared meeting's id when its reminder is tapped;
  /// [record] when its Start button was pressed.
  static void Function(String prepId, {bool record})? onPrep;

  /// Whether this system shows notifications of the app.
  static bool get _shows => isAndroid || Platform.isWindows;

  /// On Windows a notification opens a link: "meetnote:" and what to do with
  /// which meeting, in the form [parseOpen] and [parsePrep] take.
  static String link(String action, String id) =>
      'meetnote:$action/${Uri.encodeComponent(id)}';

  static Object? _fromLink(Object? args) {
    if (args is! String || !args.startsWith('meetnote:')) return args;
    // Any program or web page can open such a link: only known forms.
    final m = RegExp(r'^meetnote:(meeting|share|prep|prepRecord)/([^/]+)/?$')
        .firstMatch(args);
    if (m == null) return null;
    try {
      return {'action': m[1], 'id': Uri.decodeComponent(m[2]!)};
    } on ArgumentError {
      return null;
    }
  }

  @visibleForTesting
  static void openedForTest(Object? args) => _opened(args);

  static void _opened(Object? raw) {
    final args = _fromLink(raw);
    if (parsePrep(args) case final p?) {
      onPrep?.call(p.id, record: p.record);
    } else if (parseOpen(args) case final r?) {
      onOpen?.call(r.id, share: r.share);
    }
  }

  static void init() {
    if (!_shows) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'open') return;
      _opened(call.arguments);
    });
  }

  /// What a notification asked for: a meeting id, and whether to share it.
  static ({String id, bool share})? parseOpen(Object? args) {
    if (args is String) return (id: args, share: false);
    if (args is Map && args['id'] is String) {
      return (id: args['id'] as String, share: args['action'] == 'share');
    }
    return null;
  }

  /// The prepared meeting a reminder is about, and whether to record it.
  static ({String id, bool record})? parsePrep(Object? args) {
    if (args is Map && args['id'] is String) {
      final id = args['id'] as String;
      if (args['action'] == 'prep') return (id: id, record: false);
      if (args['action'] == 'prepRecord') return (id: id, record: true);
    }
    return null;
  }

  /// Opens what the notification that started the app is about, once.
  static Future<void> openLaunched() async {
    if (!_shows) return;
    try {
      _opened(await _ch.invokeMethod<Object?>('launchMeeting'));
    } catch (e) {
      debugPrint('notify: $e');
    }
  }

  /// Whether the user is looking at the app right now.
  static bool get appVisible =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static Future<void> show({
    required String meetingId,
    required String title,
    required String text,
    String? shareLabel,
  }) async {
    if (!_shows) return;
    try {
      if (!isAndroid) {
        await _ch.invokeMethod('show', {
          'title': title,
          'text': text,
          'link': link('meeting', meetingId),
          'button': ?shareLabel,
          if (shareLabel != null) 'buttonLink': link('share', meetingId),
        });
        return;
      }
      await _ch.invokeMethod('show', {
        // One notification per meeting: a retry replaces the old one.
        'id': _ids.putIfAbsent(meetingId, () => _next++),
        'title': title,
        'text': text,
        'meetingId': meetingId,
        'shareLabel': ?shareLabel,
        'channel': t('notif_channel_results'),
      });
    } catch (e) {
      debugPrint('notify: $e');
    }
  }

  /// Gives a notification channel that already exists its name in the app's
  /// language. The user's own choices for the channel stay.
  static Future<void> nameChannel(String id, String name, String about) async {
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('nameChannel', {
        'id': id,
        'name': name,
        'about': about,
      });
    } catch (e) {
      debugPrint('notify: $e');
    }
  }

  static final Map<String, int> _ids = {};
}
