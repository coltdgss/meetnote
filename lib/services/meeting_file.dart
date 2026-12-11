import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'docx.dart';
import 'export.dart';
import 'local_backup.dart' show androidDownloads;
import 'pdf_export.dart';

/// File formats the whole meeting can be saved as.
const meetingFileFormats = ['pdf', 'docx', 'md', 'txt'];

/// Download/MeetNote: the public one on Android (kept after the app is
/// removed), the user's Downloads\MeetNote on a computer.
Future<Directory> exportFolder() async {
  if (Platform.isAndroid) return Directory(androidDownloads);
  final d =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  return Directory('${d.path}${Platform.pathSeparator}MeetNote');
}

/// The whole meeting (details, full report, full transcript with speakers
/// and times) as the bytes of a [format] file.
Future<Uint8List> meetingFileBytes(
  Meeting m,
  String format, {
  required String title,
  bool preferJapanese = false,
}) async {
  final md = meetingMarkdown(m);
  return switch (format) {
    'pdf' => reportPdf(md, title: title, preferJapanese: preferJapanese),
    'docx' => markdownToDocx(md, title: title),
    'txt' => Uint8List.fromList(utf8.encode(markdownToText(md))),
    _ => Uint8List.fromList(utf8.encode(md)),
  };
}

/// A path in [dir] for [base].[ext] that does not overwrite an older file:
/// "name.pdf", then "name (2).pdf" and so on.
Future<File> freeFile(Directory dir, String base, String ext) async {
  final sep = Platform.pathSeparator;
  var f = File('${dir.path}$sep$base.$ext');
  for (var i = 2; await f.exists(); i++) {
    f = File('${dir.path}$sep$base ($i).$ext');
  }
  return f;
}

/// Saves the whole meeting as a [format] file in [dir] (Download/MeetNote
/// by default) and returns it.
Future<File> saveMeetingFile(
  Meeting m,
  String format, {
  required String title,
  required String fileName,
  bool preferJapanese = false,
  Directory? dir,
}) async {
  final bytes = await meetingFileBytes(
    m,
    format,
    title: title,
    preferJapanese: preferJapanese,
  );
  final folder = dir ?? await exportFolder();
  await folder.create(recursive: true);
  final d = m.createdAt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final f = await freeFile(
    folder,
    '$fileName ${d.year}-${two(d.month)}-${two(d.day)}',
    format,
  );
  await f.writeAsBytes(bytes, flush: true);
  return f;
}
