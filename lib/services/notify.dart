import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../platform.dart';

/// Notifications that a meeting is ready or failed, outside the ongoing
/// "processing" notification. Tapping one opens that meeting.
class Notify {
  static const _ch = MethodChannel('meetnote/notify');
  static int _next = 1000;

  /// Called with a meeting id when a notification is tapped.
  static void Function(String meetingId)? onOpen;

  static void init() {
    if (!isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) {
        onOpen?.call(call.arguments as String);
      }
    });
  }

  /// The meeting whose notification started the app, once.
  static Future<String?> launchMeeting() async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('launchMeeting');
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
  }) async {
    if (!isAndroid) return;
    try {
      await _ch.invokeMethod('show', {
        // One notification per meeting: a retry replaces the old one.
        'id': _ids.putIfAbsent(meetingId, () => _next++),
        'title': title,
        'text': text,
        'meetingId': meetingId,
      });
    } catch (e) {
      debugPrint('notify: $e');
    }
  }

  static final Map<String, int> _ids = {};
}
