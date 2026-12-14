import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import 'langs.dart';
import 'models.dart';
import 'native.dart';
import 'pdf_export.dart';
import 'store.dart';
import 'i18n.dart';

enum ExportFormat { txt, md, docx, pdf, srt }

String formatLabel(ExportFormat f) => switch (f) {
  ExportFormat.txt => t('export.txt'),
  ExportFormat.md => 'Markdown (.md)',
  ExportFormat.docx => 'Word (.docx)',
  ExportFormat.pdf => 'PDF (.pdf)',
  ExportFormat.srt => t('export.srt'),
};

String _who(Meeting m, Segment s) {
  final n = m.speakerLabel(s.speaker);
  return n.isEmpty ? '' : '$n: ';
}

String _header(Meeting m) {
  final d = m.created;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${m.name.isEmpty ? t('meeting.untitled') : m.name}\n'
      '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}'
      ' · ${clock(m.durationSec)}'
      ' · ${[for (final l in m.languagesUsed) langOf(l).name].join(', ')}'
      '${m.project.isEmpty ? '' : ' · ${m.project}'}';
}

/// The line that marks where the language changes, e.g. "— 日本語 —".
String langLine(String code) => '— ${langOf(code).name} —';

String toTxt(Meeting m, List<Segment> segs) {
  final b = StringBuffer('${_header(m)}\n\n');
  final marks = langMarks(m, segs);
  for (final (i, s) in segs.indexed) {
    if (marks[i] != null) b.writeln('\n${langLine(marks[i]!)}');
    b.writeln('[${clock(s.start)}] ${_who(m, s)}${s.text}');
  }
  return b.toString();
}

String toMarkdown(Meeting m, List<Segment> segs) {
  final h = _header(m).split('\n');
  final b = StringBuffer('# ${h[0]}\n\n_${h[1]}_\n\n---\n\n');
  final marks = langMarks(m, segs);
  for (final (i, s) in segs.indexed) {
    if (marks[i] != null) b.writeln('## ${langOf(marks[i]!).name}\n');
    final who = m.speakerLabel(s.speaker);
    b.writeln(
      '**[${clock(s.start)}]${who.isEmpty ? '' : ' $who'}:** ${s.text}',
    );
    b.writeln();
  }
  return b.toString();
}

String toSrt(Meeting m, List<Segment> segs) {
  String t(double v) {
    final c = clock(v, millis: true).replaceAll('.', ',');
    // SRT wants hh:mm:ss,mmm.
    final parts = c.split(':');
    return parts.length == 2
        ? '00:${parts[0]}:${parts[1]}'
        : c.padLeft(12, '0');
  }

  final b = StringBuffer();
  final marks = langMarks(m, segs);
  for (final (i, s) in segs.indexed) {
    final tag = marks[i] == null ? '' : '[${marks[i]!.toUpperCase()}] ';
    b
      ..writeln(i + 1)
      ..writeln('${t(s.start)} --> ${t(s.end)}')
      ..writeln('$tag${_who(m, s)}${s.text}')
      ..writeln();
  }
  return b.toString();
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A plain Word document: a title, a date line and one paragraph per line.
List<int> toDocx(Meeting m, List<Segment> segs) {
  final h = _header(m).split('\n');
  // Word sizes complex scripts (Arabic, Thai, Indic...) by szCs and bolds
  // them by bCs, so both are set beside sz and b.
  String props({bool bold = false, int? size, bool rtl = false}) {
    final p = [
      if (bold) '<w:b/><w:bCs/>',
      if (rtl) '<w:rtl/>',
      if (size != null) '<w:sz w:val="$size"/><w:szCs w:val="$size"/>',
    ].join();
    return p.isEmpty ? '' : '<w:rPr>$p</w:rPr>';
  }

  String run(String text, {bool bold = false, int? size, bool rtl = false}) =>
      '<w:r>${props(bold: bold, size: size, rtl: rtl)}'
      '<w:t xml:space="preserve">${_xml(text)}</w:t></w:r>';
  // A right-to-left paragraph (Arabic, Persian, Urdu, Pashto, Uyghur) runs
  // and aligns right to left in Word.
  String para(String runs, {bool rtl = false}) =>
      '<w:p>${rtl ? '<w:pPr><w:bidi/></w:pPr>' : ''}$runs</w:p>';
  String p(String text, {bool bold = false, int size = 22}) {
    final rtl = startsRightToLeft(text);
    return para(
      run(text, bold: bold, size: size, rtl: rtl),
      rtl: rtl,
    );
  }

  final body = StringBuffer()
    ..write(p(h[0], bold: true, size: 32))
    ..write(p(h[1], size: 20));
  final marks = langMarks(m, segs);
  for (final (i, s) in segs.indexed) {
    if (marks[i] != null) body.write(p(langLine(marks[i]!), bold: true));
    final who = m.speakerLabel(s.speaker);
    final rtl = startsRightToLeft(s.text);
    body.write(
      para(
        run('[${clock(s.start)}]${who.isEmpty ? '' : ' $who'}: ', bold: true) +
            run(s.text, rtl: rtl),
        rtl: rtl,
      ),
    );
  }
  final doc =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$body<w:sectPr/></w:body></w:document>';
  const types =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';
  const rels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  final a = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    a.add(ArchiveFile.bytes(name, bytes));
  }

  add('[Content_Types].xml', types);
  add('_rels/.rels', rels);
  add('word/document.xml', doc);
  return ZipEncoder().encodeBytes(a);
}

/// Writes the transcript in [f] to a file for sharing and returns its path.
Future<String> exportFile(Meeting m, List<Segment> segs, ExportFormat f) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/export');
  await dir.create(recursive: true);
  final base = Store.folderName(m);
  final path = '${dir.path}/$base.${f.name}';
  final file = File(path);
  switch (f) {
    case ExportFormat.txt:
      await file.writeAsString(toTxt(m, segs));
    case ExportFormat.md:
      await file.writeAsString(toMarkdown(m, segs));
    case ExportFormat.srt:
      await file.writeAsString(toSrt(m, segs));
    case ExportFormat.docx:
      await file.writeAsBytes(toDocx(m, segs));
    case ExportFormat.pdf:
      await writePdf(
        toMarkdown(m, segs),
        path,
        title: m.name,
        preferJapanese: m.languagesUsed.contains('ja'),
      );
  }
  return path;
}

/// Writes the report PDF to [path]. On Android the phone's own text engine
/// lays it out, so every script comes out shaped right (Thai, Arabic,
/// Indic scripts, Myanmar, Khmer...) with the phone's fonts and nothing to
/// download. Elsewhere, or if that fails, the Dart layout is used, which
/// handles Latin, Cyrillic, Greek, Chinese, Japanese and Korean only.
/// Returns whether the phone's engine made it.
Future<bool> writePdf(
  String markdown,
  String path, {
  String title = '',
  bool preferJapanese = false,
  bool? native,
}) async {
  if (native ?? Platform.isAndroid) {
    if (await Native.markdownPdf(
      markdown,
      path: path,
      preferJapanese: preferJapanese,
    )) {
      return true;
    }
  }
  await File(path).writeAsBytes(
    await reportPdf(markdown, title: title, preferJapanese: preferJapanese),
  );
  return false;
}
