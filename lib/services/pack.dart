/// Several meetings at once as files to send: one report file per meeting,
/// their recordings if wanted, packed in one .zip or left as loose files.
library;

import 'dart:io';

import 'package:archive/archive_io.dart';

import '../models.dart';
import 'meeting_file.dart';

/// One meeting to pack: its title and where its recording is.
typedef PackItem = ({Meeting meeting, String title, String audioPath});

/// A file name from a meeting title, safe on every system.
String safeFileName(String title) {
  final n = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final short = n.length > 60 ? n.substring(0, 60).trim() : n;
  return short.isEmpty ? 'MeetNote' : short;
}

String _two(int v) => v.toString().padLeft(2, '0');

String _day(DateTime d) {
  final l = d.toLocal();
  return '${l.year}-${_two(l.month)}-${_two(l.day)}';
}

/// "name 2026-12-18", then "name 2026-12-18 (2)" when two meetings of the
/// same day share a title, so no file overwrites another.
String _uniqueBase(Set<String> used, String base) {
  var b = base;
  for (var i = 2; !used.add(b.toLowerCase()); i++) {
    b = '$base ($i)';
  }
  return b;
}

/// Bytes of the recordings of [items] that exist on disk.
Future<int> audioBytes(List<PackItem> items) async {
  var total = 0;
  for (final i in items) {
    final f = File(i.audioPath);
    if (await f.exists()) total += await f.length();
  }
  return total;
}

/// Writes the files for [items] into [dir]: for each meeting the whole
/// meeting (details, report, transcript) as a [format] file and, with
/// [withAudio], its recording. With [zip] everything goes into one .zip
/// named [zipName] and only that file is returned. Recordings are stored
/// in the .zip as they are (they are already compressed, and a long one
/// is never read into memory). Without [zip], recordings are copied into
/// [dir] only with [copyAudio]; otherwise their own files are returned, so
/// sharing a long recording makes no copy of it. No older file is ever
/// overwritten.
Future<List<File>> packMeetings(
  List<PackItem> items, {
  required String format,
  required bool withAudio,
  required bool zip,
  required Directory dir,
  String zipName = 'MeetNote',
  bool copyAudio = false,
  bool preferJapanese = false,
}) async {
  await dir.create(recursive: true);
  final sep = Platform.pathSeparator;
  final used = <String>{};
  // A .zip is built from files in a folder of its own, removed after.
  final stage = zip
      ? await Directory(
          '${dir.path}${sep}pack-${DateTime.now().microsecondsSinceEpoch}',
        ).create(recursive: true)
      : dir;
  final files = <(File, String, bool)>[]; // file, name in zip, is audio
  for (final i in items) {
    final base = _uniqueBase(
      used,
      '${safeFileName(i.title)} ${_day(i.meeting.createdAt)}',
    );
    final bytes = await meetingFileBytes(
      i.meeting,
      format,
      title: i.title,
      preferJapanese: preferJapanese,
    );
    final doc = await freeFile(stage, base, format);
    await doc.writeAsBytes(bytes, flush: true);
    files.add((doc, '$base.$format', false));
    if (withAudio) {
      final a = File(i.audioPath);
      if (await a.exists()) {
        final dot = i.audioPath.lastIndexOf('.');
        final ext = dot < 0 ? 'audio' : i.audioPath.substring(dot + 1);
        final keep = !zip && copyAudio
            ? await a.copy((await freeFile(stage, base, ext)).path)
            : a;
        files.add((keep, '$base.$ext', true));
      }
    }
  }
  if (!zip) return [for (final (f, _, _) in files) f];
  final out = await freeFile(dir, zipName, 'zip');
  final enc = ZipFileEncoder()..create(out.path);
  try {
    for (final (f, name, audio) in files) {
      await enc.addFile(f, name, audio ? ZipFileEncoder.store : null);
    }
  } finally {
    await enc.close();
  }
  await stage.delete(recursive: true);
  return [out];
}
