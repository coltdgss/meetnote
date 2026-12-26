/// The app's own log: everything printed with debugPrint and every
/// uncaught error, kept in memory and in a small file, so a bug report can
/// say what happened even after the app was closed.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform.dart';

class AppLog {
  AppLog._();
  static final AppLog instance = AppLog._();

  /// Lines kept in memory, and the most bytes the log file grows to before
  /// it starts again (the previous file is kept as .old).
  static const maxLines = 800;
  static const maxFileBytes = 400 * 1000;

  final List<String> lines = [];
  IOSink? _sink;
  File? _file;
  int _written = 0;

  /// Starts collecting: wraps debugPrint and records uncaught errors.
  Future<void> start() async {
    try {
      final dir = await appDocumentsDir();
      _file = File('${dir.path}${Platform.pathSeparator}app_log.txt');
      if (await _file!.exists() && await _file!.length() > maxFileBytes) {
        await _file!.rename('${_file!.path}.old');
      }
      _written = await _file!.exists() ? await _file!.length() : 0;
      _sink = _file!.openWrite(mode: FileMode.append);
    } catch (_) {}
    final print = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      add(message ?? '');
      print(message, wrapWidth: wrapWidth);
    };
    final flutterError = FlutterError.onError;
    FlutterError.onError = (d) {
      add('ERROR ${d.exceptionAsString()}\n${d.stack ?? ''}');
      flutterError?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, st) {
      add('UNCAUGHT $e\n$st');
      return false;
    };
    add('--- app start');
  }

  void add(String message) {
    final line =
        '${DateTime.now().toIso8601String()} ${redactSecrets(message)}';
    lines.add(line);
    if (lines.length > maxLines) lines.removeRange(0, lines.length - maxLines);
    final sink = _sink;
    if (sink == null || _written > maxFileBytes) return;
    sink.writeln(line);
    _written += line.length + 1;
  }

  /// The log file's lines (previous file first), or the memory copy.
  Future<String> read() async {
    await _sink?.flush();
    final f = _file;
    if (f == null) return lines.join('\n');
    final parts = <String>[];
    for (final p in ['${f.path}.old', f.path]) {
      final x = File(p);
      if (await x.exists()) parts.add(await x.readAsString());
    }
    final all = parts.join('\n').split('\n');
    // The last part is what matters; a report stays small.
    return all.skip(all.length > 3000 ? all.length - 3000 : 0).join('\n');
  }
}

/// Removes anything that looks like an API key or a sign-in token.
///
/// Links lose everything after "?": download links are signed there, and
/// some services take the key there.
String redactSecrets(String s) => s
    .replaceAllMapped(
      RegExp(r'(https?://[^\s?"]+)\?[^\s"]+'),
      (m) => '${m[1]}?***',
    )
    .replaceAll(RegExp(r'eyJ[A-Za-z0-9_\-]{10,}(\.[A-Za-z0-9_\-]+)*'), 'eyJ***')
    .replaceAll(RegExp(r'sk-[A-Za-z0-9_\-]{12,}'), 'sk-***')
    .replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]{20,}'), 'AIza***')
    .replaceAll(RegExp(r'ya29\.[0-9A-Za-z_\-\.]{20,}'), 'ya29.***')
    .replaceAllMapped(
      RegExp(
        r'((?:key|token|authorization|api[_-]?key)["=: ]+)[^\s"&,]{12,}',
        caseSensitive: false,
      ),
      (m) => '${m[1]}***',
    );
