import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Windows: makes the app's window small and keeps it above other programs,
/// for reading a translation while Zoom, Teams... is in front.
class FloatWindow {
  FloatWindow._();
  static final instance = FloatWindow._();

  static const _channel = MethodChannel('meetnote/window');

  @visibleForTesting
  static bool? supportedForTest;

  bool get supported => supportedForTest ?? Platform.isWindows;

  /// The window is small now.
  bool on = false;

  /// Makes the window small, or puts it back. Returns whether it is small.
  Future<bool> set(bool value) async {
    if (!supported || value == on) return on;
    try {
      await _channel.invokeMethod<void>('float', value);
      on = value;
    } catch (e) {
      debugPrint('small window failed: $e');
    }
    return on;
  }
}
