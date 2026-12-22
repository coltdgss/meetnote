import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../platform.dart';
import 'record_screen.dart';
import 'recording_host.dart';
import 'widgets.dart' show confirmAction;

/// What people expect of a computer program, around every page: the mouse's
/// back button and Alt+Left go back, and closing the window while recording
/// asks first. On a phone it changes nothing.
class DesktopFrame extends StatefulWidget {
  const DesktopFrame({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<DesktopFrame> createState() => _DesktopFrameState();
}

class _DesktopFrameState extends State<DesktopFrame> {
  AppLifecycleListener? _exit;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (isDesktop) {
      _exit = AppLifecycleListener(onExitRequested: _onExit);
    }
  }

  @override
  void dispose() {
    _exit?.dispose();
    super.dispose();
  }

  /// The pages in front: the recording screen has its own.
  NavigatorState? get _front => RecordingHost.instance.visible
      ? RecordingHost.instance.navigatorKey.currentState
      : widget.navigatorKey.currentState;

  void _back() => _front?.maybePop();

  Future<AppExitResponse> _onExit() async {
    final host = RecordingHost.instance;
    if (!host.active || RecordScreen.activeId == null) {
      // Just stopped: let the sound file and the words be saved.
      await _saved();
      return AppExitResponse.exit;
    }
    final context = _front?.context;
    if (_asking || context == null) return AppExitResponse.cancel;
    _asking = true;
    try {
      final ok = await confirmAction(
        context,
        t('exit_recording').replaceAll('{x}', t('process_now')),
        action: t('exit_stop_save'),
      );
      if (!ok) return AppExitResponse.cancel;
      host.closing = true;
      // It may have been stopped while the question was open.
      if (host.active) host.onStop?.call();
      await _saved();
      return AppExitResponse.exit;
    } finally {
      _asking = false;
    }
  }

  /// Waits until the stopped recording is on disk, at most 40 seconds.
  Future<void> _saved() async {
    for (var i = 0; i < 200 && RecordScreen.activeId != null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return widget.child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): _back,
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) _back();
        },
        child: widget.child,
      ),
    );
  }
}
