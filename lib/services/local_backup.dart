/// Backup on the phone itself, without Google: one .zip file with every
/// meeting (audio, transcript, analysis, report), the project tree, people
/// and voice samples, and the glossary and learned data. The file goes to
/// Download/MeetNote or anywhere through the share sheet, and can be
/// restored on this or another phone. API keys are never included.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../platform.dart';
import '../projects.dart';
import '../settings.dart';
import '../storage.dart';
import 'people.dart';
import 'sync.dart';

const backupManifest = 'meetnote-backup.json';

/// Public Download folder on Android; files there stay after the app is
/// removed.
const androidDownloads = '/storage/emulated/0/Download/MeetNote';

/// Extensions already compressed, stored without compressing again.
const _packed = {
  'm4a',
  'mp3',
  'ogg',
  'opus',
  'aac',
  'webm',
  'flac',
  'onnx',
  'zip',
};

class RestoreResult {
  int added = 0, updated = 0, merged = 0, kept = 0;
  int get changed => added + updated + merged;
}

String backupFileName(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'meetnote-backup-${t.year}${two(t.month)}${two(t.day)}-'
      '${two(t.hour)}${two(t.minute)}.zip';
}

/// Zips [files] (relative paths under [docs]) into [zipPath], with a
/// manifest that keeps each file's modification time.
Future<void> writeBackupZip(
  Directory docs,
  Map<String, LocalInfo> files,
  String zipPath, {
  void Function(int done, int total)? onProgress,
}) async {
  final enc = ZipFileEncoder()..create(zipPath);
  try {
    final manifest = {
      'app': 'meetnote',
      'version': 1,
      'created': DateTime.now().toUtc().toIso8601String(),
      'files': {for (final e in files.entries) e.key: e.value.mtime},
    };
    enc.addArchiveFile(
      ArchiveFile.string(backupManifest, jsonEncode(manifest)),
    );
    var done = 0;
    for (final path in files.keys) {
      final ext = path.substring(path.lastIndexOf('.') + 1).toLowerCase();
      await enc.addFile(
        File('${docs.path}/$path'),
        path,
        _packed.contains(ext) ? ZipFileEncoder.store : null,
      );
      onProgress?.call(++done, files.length);
    }
  } finally {
    await enc.close();
  }
}

/// Copies files from an unpacked backup into [docs]. A file is taken when
/// it is missing here or the backup's copy is newer; the project tree and
/// learned data are merged. Nothing on the phone is deleted.
Future<RestoreResult> restoreFromDir(
  Directory unpacked,
  Directory docs, {
  Set<String> busyMeetings = const {},
}) async {
  final mf = File('${unpacked.path}/$backupManifest');
  if (!await mf.exists()) throw const FormatException('not_a_backup');
  final manifest = jsonDecode(await mf.readAsString()) as Map;
  if (manifest['app'] != 'meetnote') {
    throw const FormatException('not_a_backup');
  }
  final files = (manifest['files'] as Map?) ?? const {};
  final out = RestoreResult();
  for (final e in files.entries) {
    final path = '${e.key}';
    if (path.contains('..') || path.startsWith('/')) continue;
    if (!shouldSync(path, busyMeetings: busyMeetings)) continue;
    final src = File('${unpacked.path}/$path');
    if (!await src.exists()) continue;
    final dst = File('${docs.path}/$path');
    final mtime = (e.value as num?)?.toInt() ?? 0;
    if (await dst.exists() && mergedFiles.contains(path)) {
      try {
        final mine =
            jsonDecode(await dst.readAsString()) as Map<String, dynamic>;
        final theirs =
            jsonDecode(await src.readAsString()) as Map<String, dynamic>;
        final merged = path == learnedFile
            ? mergeLearned(mine, theirs)
            : ProjectTree.merge(
                ProjectTree.fromJson(mine),
                ProjectTree.fromJson(theirs),
              ).toJson();
        await dst.writeAsString(jsonEncode(merged));
        out.merged++;
        continue;
      } catch (_) {
        // A damaged file here: take the backup's copy below.
      }
    }
    final exists = await dst.exists();
    if (exists &&
        (await dst.lastModified()).millisecondsSinceEpoch >= mtime &&
        !mergedFiles.contains(path)) {
      out.kept++;
      continue;
    }
    await dst.parent.create(recursive: true);
    final tmp = File('${dst.path}.part');
    await src.copy(tmp.path);
    await tmp.rename(dst.path);
    if (mtime > 0) {
      try {
        await dst.setLastModified(DateTime.fromMillisecondsSinceEpoch(mtime));
      } catch (_) {}
    }
    if (isMeetingJson(path)) {
      MeetingStore.instance.restored(path.split('/')[1]);
    }
    exists ? out.updated++ : out.added++;
  }
  return out;
}

class LocalBackup extends ChangeNotifier {
  LocalBackup._();
  static final LocalBackup instance = LocalBackup._();

  bool running = false;

  /// e.g. "12/40" while zipping.
  String progress = '';

  /// Where the last backup was saved, and when.
  String? lastPath;
  DateTime? lastTime;

  /// Make a backup in Download/MeetNote once a day when the app opens.
  bool daily = false;

  /// Daily backups kept; older ones made by the app are removed.
  static const keep = 3;

  bool _ready = false;
  late SharedPreferences _prefs;

  Future<void> init() async {
    if (_ready) return;
    _prefs = await SharedPreferences.getInstance();
    daily = _prefs.getBool('localDaily') ?? false;
    lastPath = _prefs.getString('localLastPath');
    final t = _prefs.getString('localLastTime');
    lastTime = t == null ? null : DateTime.tryParse(t);
    _ready = true;
    notifyListeners();
  }

  Future<void> setDaily(bool v) async {
    await init();
    daily = v;
    await _prefs.setBool('localDaily', v);
    notifyListeners();
  }

  /// Makes a backup zip in the app's cache folder and returns it.
  Future<File> create() async {
    await init();
    if (running) throw StateError('busy');
    running = true;
    progress = '';
    notifyListeners();
    try {
      final docs = await appDocumentsDir();
      await prepareBackupFiles(docs);
      final files = await scanBackupFiles(docs);
      final tmp = await getTemporaryDirectory();
      // Only one backup at a time in the cache.
      await for (final f in tmp.list()) {
        if (f is File && f.path.contains('meetnote-backup-')) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
      final zip = File('${tmp.path}/${backupFileName(DateTime.now())}');
      await writeBackupZip(
        docs,
        files,
        zip.path,
        onProgress: (d, n) {
          progress = '$d/$n';
          notifyListeners();
        },
      );
      return zip;
    } finally {
      running = false;
      progress = '';
      notifyListeners();
    }
  }

  /// Download/MeetNote: the public one on Android, the user's Downloads
  /// folder on a computer.
  Future<Directory?> _downloads() async {
    if (Platform.isAndroid) return Directory(androidDownloads);
    final d = await getDownloadsDirectory();
    return d == null
        ? null
        : Directory('${d.path}${Platform.pathSeparator}MeetNote');
  }

  /// Copies a backup into Download/MeetNote. Returns the saved path, or
  /// null when the folder cannot be written (then use the share sheet).
  Future<String?> saveToDownloads(File zip) async {
    try {
      final dir = await _downloads();
      if (dir == null) return null;
      await dir.create(recursive: true);
      final name = zip.uri.pathSegments.last;
      final out = await zip.copy('${dir.path}${Platform.pathSeparator}$name');
      lastPath = out.path;
      lastTime = DateTime.now();
      await _prefs.setString('localLastPath', lastPath!);
      await _prefs.setString('localLastTime', lastTime!.toIso8601String());
      notifyListeners();
      return out.path;
    } catch (e) {
      debugPrint('backup: cannot write Download: $e');
      return null;
    }
  }

  /// The daily backup, when it is on and the last one is a day old.
  Future<void> dailyIfDue() async {
    await init();
    if (!daily || running) return;
    if (lastTime != null &&
        DateTime.now().difference(lastTime!) < const Duration(hours: 20)) {
      return;
    }
    try {
      final zip = await create();
      if (await saveToDownloads(zip) != null) await _pruneOld();
      await zip.delete();
    } catch (e) {
      debugPrint('backup: daily failed: $e');
    }
  }

  Future<void> _pruneOld() async {
    try {
      final dir = await _downloads();
      if (dir == null) return;
      final files = [
        await for (final f in dir.list())
          if (f is File &&
              RegExp(r'meetnote-backup-\d{8}-\d{4}\.zip$').hasMatch(f.path))
            f,
      ]..sort((a, b) => b.path.compareTo(a.path));
      for (final f in files.skip(keep)) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// Restores a backup zip into this phone's data.
  Future<RestoreResult> restore(File zip) async {
    await init();
    if (running) throw StateError('busy');
    running = true;
    progress = '';
    notifyListeners();
    final tmp = await getTemporaryDirectory();
    final unpacked = Directory('${tmp.path}/restore');
    try {
      if (await unpacked.exists()) await unpacked.delete(recursive: true);
      final input = InputFileStream(zip.path);
      try {
        final archive = ZipDecoder().decodeStream(input);
        await extractArchiveToDisk(archive, unpacked.path);
      } finally {
        await input.close();
      }
      final docs = await appDocumentsDir();
      // The glossary and learned data on this phone, so the merge keeps them.
      await prepareBackupFiles(docs);
      final r = await restoreFromDir(
        unpacked,
        docs,
        busyMeetings: busyMeetingIds(),
      );
      await ProjectStore.instance.load(force: true);
      await PeopleStore.instance.reload();
      try {
        final lf = File('${docs.path}/$learnedFile');
        if (await lf.exists()) {
          await applyLearned(
            Settings.instance,
            jsonDecode(await lf.readAsString()) as Map<String, dynamic>,
          );
        }
      } catch (_) {}
      return r;
    } finally {
      try {
        if (await unpacked.exists()) await unpacked.delete(recursive: true);
      } catch (_) {}
      running = false;
      notifyListeners();
    }
  }
}
