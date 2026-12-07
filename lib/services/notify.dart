import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../platform.dart';

/// Notifications that a meeting is ready or failed, outside the ongoing
/// "processing" notification. Tapping one opens that meeting.
class Notify {
  static const _ch = MethodChannel('meetnote/notify');
  static int _next = 1000;

  /// Called with a meeting id when a notification is tapped; [share] when
  /// its Share button was pressed.
  static void Function(String meetingId, {bool share})? onOpen;

  static void init() {
    if (!isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'open') return;
      final r = parseOpen(call.arguments);
      if (r != null) onOpen?.call(r.id, share: r.share);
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

  /// The meeting whose notification started the app, once.
  static Future<({String id, bool share})?> launchMeeting() async {
    if (!isAndroid) return null;
    try {
      return parseOpen(await _ch.invokeMethod<Object?>('launchMeeting'));
    } catch (_) {
      return null;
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
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('show', {
        // One notification per meeting: a retry replaces the old one.
        'id': _ids.putIfAbsent(meetingId, () => _next++),
        'title': title,
        'text': text,
        'meetingId': meetingId,
        'shareLabel': ?shareLabel,
      });
    } catch (e) {
      debugPrint('notify: $e');
    }
  }

  static final Map<String, int> _ids = {};
}
