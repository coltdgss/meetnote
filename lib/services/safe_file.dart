/// Reading and replacing small JSON files so that Windows does not refuse.
///
/// A file is replaced by writing a temporary file and renaming it over the
/// old one, so a crash never leaves half a file. On Windows that rename is
/// refused ("Access is denied", errno 5) while anything has the old file
/// open: the meeting list reading it at the same moment, OneDrive uploading
/// it, or an antivirus scanning it. Those locks last a moment, so the rename
/// is tried again, and as a last resort the file is written in place.
/// Writes and reads of one file inside the app also wait for each other.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Pauses between tries of a refused rename or read: about 6 s in all,
/// longer than OneDrive or an antivirus usually holds a small file.
const List<Duration> _backoff = [
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 400),
  Duration(milliseconds: 800),
  Duration(milliseconds: 1500),
  Duration(milliseconds: 3000),
];

/// The last queued operation on each file (by path).
final Map<String, Future<void>> _locks = {};
int _tmpCounter = 0;

/// Renames a file; tests replace it to act like a locked Windows file.
@visibleForTesting
Future<void> Function(File from, String to) renameForTest = _rename;
Future<void> _rename(File from, String to) => from.rename(to);

/// Shorter pauses in tests.
@visibleForTesting
bool fastRetriesForTest = false;

Duration _pause(Duration d) =>
    fastRetriesForTest ? const Duration(milliseconds: 1) : d;

String _key(String path) {
  final p = File(path).absolute.path.replaceAll('\\', '/');
  return Platform.isWindows ? p.toLowerCase() : p;
}

/// Runs [op] after every earlier operation on [path] has finished.
Future<T> withFileLock<T>(String path, Future<T> Function() op) {
  final key = _key(path);
  final before = _locks[key] ?? Future<void>.value();
  final done = Completer<void>();
  final mine = done.future;
  _locks[key] = mine;
  return before.then((_) => op()).whenComplete(() {
    done.complete();
    if (identical(_locks[key], mine)) _locks.remove(key);
  });
}

/// Replaces [file] with [text], safely and in order with other writes.
Future<void> writeFileSafely(File file, String text) =>
    writeBytesSafely(file, utf8.encode(text));

Future<void> writeBytesSafely(File file, List<int> bytes) =>
    withFileLock(file.path, () => _replace(file, bytes));

Future<void> _replace(File file, List<int> bytes) async {
  // A name of its own, so two writers never share one temporary file.
  final tmp = File('${file.path}.${pid}_${_tmpCounter++}.tmp');
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    Object? last;
    for (var i = 0; i <= _backoff.length; i++) {
      try {
        await renameForTest(tmp, file.path);
        return;
      } on FileSystemException catch (e) {
        last = e;
        if (i < _backoff.length) await Future.delayed(_pause(_backoff[i]));
      }
    }
    // Still refused: write over the file itself. Windows allows that while
    // others only read it, where it refuses the rename.
    try {
      await _retry(() => file.writeAsBytes(bytes, flush: true));
    } on FileSystemException {
      throw last!;
    }
  } finally {
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
  }
}

/// Reads [file] as text, waiting for a write to it and trying again while
/// another program holds it.
Future<String> readFileSafely(File file) =>
    withFileLock(file.path, () => _retry(() => file.readAsString()));

/// Ending of the copies [keepDamagedCopy] makes, before their time.
const damagedMark = '.damaged-';

/// Keeps a copy of [file], whose content could not be understood, beside it
/// before the app goes on without it and later saves over it.
Future<void> keepDamagedCopy(File file) async {
  try {
    await file.copy(
      '${file.path}$damagedMark${DateTime.now().millisecondsSinceEpoch}',
    );
  } catch (e) {
    debugPrint('no copy kept of damaged ${file.path}: $e');
  }
}

Future<T> _retry<T>(Future<T> Function() op) async {
  for (var i = 0; ; i++) {
    try {
      return await op();
    } on PathNotFoundException {
      rethrow;
    } on FileSystemException {
      if (i >= 3) rethrow;
      await Future.delayed(_pause(_backoff[i + 2]));
    }
  }
}
