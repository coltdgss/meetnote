/// Where the Windows app keeps meetings, people and projects.
///
/// It used to be Documents\MeetNote. On many computers Documents is synced
/// by OneDrive, which holds files while it uploads them, so saving a meeting
/// was refused ("Access is denied") and every recording was uploaded too.
/// The data now lives in Downloads\MeetNote by default, and the user can
/// pick another folder in Backup settings. Old data is copied over once;
/// the old folder is left as it was, with a note saying where data went.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const dataDirPref = 'dataDir';
const _appFolder = 'MeetNote';
const movedNoteName = 'DA_CHUYEN_DU_LIEU.txt';

/// The file naming a data folder, so Drive sync knows it again after it was
/// moved and never takes another folder for it. Hidden, so not synced.
const folderMark = '.meetnote-folder';

String _join(String a, String b) => a.endsWith(Platform.pathSeparator)
    ? '$a$b'
    : '$a${Platform.pathSeparator}$b';

/// True when [dir] holds MeetNote data, not only backup zips.
Future<bool> hasMeetNoteData(Directory dir) async {
  final meetings = Directory(_join(dir.path, 'meetings'));
  if (await meetings.exists() && !await meetings.list().isEmpty) return true;
  for (final name in ['projects.json', 'people']) {
    if (await FileSystemEntity.type(_join(dir.path, name)) !=
        FileSystemEntityType.notFound) {
      return true;
    }
  }
  return false;
}

/// Copies everything in [from] into [to], all or nothing: it is copied into
/// a folder beside [to] first and moved into place only once complete, so a
/// copy cut off half way never looks like real data. [from] is not changed.
Future<void> copyMeetNoteData(Directory from, Directory to) async {
  final staging = Directory('${to.path}.copying');
  if (await staging.exists()) await staging.delete(recursive: true);
  await staging.create(recursive: true);
  try {
    await _copyTree(from, staging);
    await to.create(recursive: true);
    await for (final e in staging.list()) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final dest = _join(to.path, name);
      // [to] holds no data (checked before), at most empty folders.
      if (await FileSystemEntity.type(dest) != FileSystemEntityType.notFound) {
        await File(dest).delete(recursive: true).catchError((_) => File(dest));
        if (await Directory(dest).exists()) {
          await Directory(dest).delete(recursive: true);
        }
      }
      await e.rename(dest);
    }
  } finally {
    if (await staging.exists()) {
      await staging.delete(recursive: true).catchError((_) => staging);
    }
  }
}

Future<void> _copyTree(Directory from, Directory to) async {
  await for (final e in from.list(followLinks: false)) {
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    // Half-written files, and the note left in an old folder.
    if (name.endsWith('.tmp') || name == movedNoteName) continue;
    final dest = _join(to.path, name);
    if (e is Directory) {
      // A folder that held data before (Downloads\MeetNote inside the old
      // one, say) is not copied into itself.
      if (to.path.startsWith(e.path)) continue;
      await Directory(dest).create(recursive: true);
      await _copyTree(e, Directory(dest));
    } else if (e is File) {
      await e.copy(dest);
    }
  }
}

/// Leaves a note in the old folder saying where the data went. The folder's
/// name went with the data (see [folderMark]): used again one day, the old
/// folder counts as another one, or what was added since would look deleted.
Future<void> writeMovedNote(Directory old, Directory now) async {
  try {
    final mark = File(_join(old.path, folderMark));
    if (await mark.exists()) await mark.delete();
  } catch (_) {}
  try {
    await File(_join(old.path, movedNoteName)).writeAsString(
      'Du lieu MeetNote da duoc chuyen sang / MeetNote data moved to:\r\n'
      '${now.path}\r\n\r\n'
      'Thu muc nay la ban cu, co the xoa khi da kiem tra du lieu moi.\r\n'
      'This folder is the old copy; delete it once the new one looks right.\r\n',
    );
  } catch (_) {}
}

/// The data folder for a computer. [prefs], [documents] and [downloads]
/// are given in tests.
Future<Directory> resolveDesktopDataDir({
  SharedPreferences? prefs,
  Directory? documents,
  Directory? downloads,
}) async {
  prefs ??= await SharedPreferences.getInstance();
  documents ??= await getApplicationDocumentsDirectory();
  downloads ??= await getDownloadsDirectory();
  final old = Directory(_join(documents.path, _appFolder));
  final fallback = downloads == null
      ? old
      : Directory(_join(downloads.path, _appFolder));

  final saved = prefs.getString(dataDirPref);
  if (saved != null && saved.isNotEmpty) {
    try {
      final d = Directory(saved);
      await d.create(recursive: true);
      return d;
    } catch (e) {
      // A drive that is not plugged in: work in the default folder for now
      // and keep the choice for when it is back.
      debugPrint('data folder $saved not usable: $e');
      await fallback.create(recursive: true);
      return fallback;
    }
  }

  // First start of a version that has a data folder of its own.
  if (fallback.path != old.path &&
      await old.exists() &&
      await hasMeetNoteData(old)) {
    if (!await hasMeetNoteData(fallback)) {
      try {
        await copyMeetNoteData(old, fallback);
      } catch (e) {
        // Keep working where the data is, and try again next start.
        debugPrint('moving data out of Documents failed: $e');
        return old;
      }
    }
    await writeMovedNote(old, fallback);
  }
  await fallback.create(recursive: true);
  await prefs.setString(dataDirPref, fallback.path);
  return fallback;
}

/// Where the data would go if the user picks [picked]: a MeetNote folder
/// inside it, unless it already is one.
Directory dataDirInside(String picked) {
  final base = picked.replaceAll(RegExp(r'[\\/]+$'), '');
  final last = base.split(RegExp(r'[\\/]')).last;
  return last.toLowerCase() == _appFolder.toLowerCase()
      ? Directory(base)
      : Directory(_join(base, _appFolder));
}

/// Moves to [to]: copies the data there unless it already holds MeetNote
/// data (then that is used as it is), and remembers the choice. The app
/// must be restarted to use it.
Future<void> switchDataDir(Directory from, Directory to) async {
  if (to.absolute.path == from.absolute.path) return;
  if (!await hasMeetNoteData(to)) {
    await copyMeetNoteData(from, to);
    await writeMovedNote(from, to);
  }
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(dataDirPref, to.path);
}
