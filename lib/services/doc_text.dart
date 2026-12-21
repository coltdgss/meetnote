/// Reads the text of a document the user adds to a meeting's preparation
/// (tài liệu cuộc họp): PDF, Word, PowerPoint, Excel and plain text files,
/// picked on the device or from Google Drive (through the system's file
/// picker on Android, the Drive folder on Windows).
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

/// File types the picker offers.
const docExtensions = [
  'pdf',
  'docx',
  'pptx',
  'xlsx',
  'txt',
  'md',
  'csv',
  'tsv',
  'json',
  'html',
  'htm',
];

/// The most text kept from one file.
const maxDocChars = 60000;

/// Raised when a file's text cannot be read (unknown type, scanned PDF
/// without text, damaged file).
class DocTextException implements Exception {
  DocTextException(this.reason);

  /// unsupported, empty or unreadable.
  final String reason;
  @override
  String toString() => 'DocTextException($reason)';
}

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// The text of the file at [path] ([name] gives its type), cut to
/// [maxDocChars].
Future<String> extractDocText(String path, {String? name}) async {
  final ext = _ext(name ?? path);
  if (!docExtensions.contains(ext)) throw DocTextException('unsupported');
  String text;
  try {
    text = switch (ext) {
      'pdf' => await _pdfText(path),
      _ => docBytesText(await File(path).readAsBytes(), ext),
    };
  } on DocTextException {
    rethrow;
  } catch (e) {
    debugPrint('document text unreadable ($ext): $e');
    throw DocTextException('unreadable');
  }
  text = tidyText(text);
  if (text.isEmpty) throw DocTextException('empty');
  return text.length > maxDocChars
      ? '${text.substring(0, maxDocChars)}…'
      : text;
}

Future<String> _pdfText(String path) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openFile(path);
  try {
    final b = StringBuffer();
    for (final page in doc.pages) {
      final t = await page.loadText();
      if (t != null) b.writeln(t.fullText);
      if (b.length > maxDocChars) break;
    }
    return b.toString();
  } finally {
    await doc.dispose();
  }
}

/// The text of a non-PDF file's [bytes] of type [ext].
String docBytesText(Uint8List bytes, String ext) => switch (ext) {
  'docx' => docxText(bytes),
  'pptx' => pptxText(bytes),
  'xlsx' => xlsxText(bytes),
  'html' || 'htm' => htmlText(_decode(bytes)),
  _ => _decode(bytes),
};

String _decode(Uint8List bytes) {
  // UTF-8 (with or without BOM); a file in another encoding still gives
  // what it can.
  final s = utf8.decode(bytes, allowMalformed: true);
  return s.startsWith('\uFEFF') ? s.substring(1) : s;
}

String _zipFile(Archive zip, String name) {
  final f = zip.findFile(name);
  if (f == null) return '';
  return utf8.decode(f.content, allowMalformed: true);
}

/// Text of a Word file: one paragraph per line, tabs and line breaks kept.
String docxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final xml = _zipFile(zip, 'word/document.xml');
  return _ooxmlText(
    xml,
    text: 'w:t',
    paragraph: 'w:p',
    tab: 'w:tab',
    br: 'w:br',
  );
}

/// Text of a PowerPoint file, slide by slide.
String pptxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final slide = RegExp(r'^ppt/slides/slide(\d+)\.xml$');
  final names =
      [
        for (final f in zip.files)
          if (slide.hasMatch(f.name)) f.name,
      ]..sort(
        (a, b) =>
            int.parse(slide.firstMatch(a)!.group(1)!)
                .compareTo(int.parse(slide.firstMatch(b)!.group(1)!)),
      );
  final b = StringBuffer();
  for (final (i, n) in names.indexed) {
    final text = _ooxmlText(
      _zipFile(zip, n),
      text: 'a:t',
      paragraph: 'a:p',
      tab: 'a:tab',
      br: 'a:br',
    ).trim();
    if (text.isEmpty) continue;
    b
      ..writeln('[${i + 1}]')
      ..writeln(text)
      ..writeln();
  }
  return b.toString();
}

/// Text of an Excel file: each sheet's rows, cells split by tabs.
String xlsxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final shared = <String>[
    for (final si in RegExp(
      r'<si>(.*?)</si>',
      dotAll: true,
    ).allMatches(_zipFile(zip, 'xl/sharedStrings.xml')))
      _xmlUnescape(
        RegExp(
          r'<t[^>]*>(.*?)</t>',
          dotAll: true,
        ).allMatches(si.group(1)!).map((m) => m.group(1)!).join(),
      ),
  ];
  final sheet = RegExp(r'^xl/worksheets/sheet(\d+)\.xml$');
  final names = [
    for (final f in zip.files)
      if (sheet.hasMatch(f.name)) f.name,
  ]..sort();
  final b = StringBuffer();
  for (final n in names) {
    for (final row in RegExp(
      r'<row[^>]*>(.*?)</row>',
      dotAll: true,
    ).allMatches(_zipFile(zip, n))) {
      final cells = <String>[];
      for (final c in RegExp(
        r'<c([^>]*?)(?:/>|>(.*?)</c>)',
        dotAll: true,
      ).allMatches(row.group(1)!)) {
        final attrs = c.group(1)!;
        final body = c.group(2) ?? '';
        final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
        final inline = RegExp(
          r'<t[^>]*>(.*?)</t>',
          dotAll: true,
        ).allMatches(body).map((m) => m.group(1)!).join();
        var value = '';
        if (attrs.contains('t="s"') && v != null) {
          final i = int.tryParse(v.group(1)!.trim());
          value = i != null && i < shared.length ? shared[i] : '';
        } else if (inline.isNotEmpty) {
          value = _xmlUnescape(inline);
        } else if (v != null) {
          value = _xmlUnescape(v.group(1)!);
        }
        cells.add(value.trim());
      }
      while (cells.isNotEmpty && cells.last.isEmpty) {
        cells.removeLast();
      }
      if (cells.isNotEmpty) b.writeln(cells.join('\t'));
    }
    b.writeln();
  }
  return b.toString();
}

String _ooxmlText(
  String xml, {
  required String text,
  required String paragraph,
  required String tab,
  required String br,
}) {
  final b = StringBuffer();
  final token = RegExp(
    '<$text(?:\\s[^>]*)?>(.*?)</$text>|</$paragraph>|<$tab\\s*/>|<$br\\s*/>',
    dotAll: true,
  );
  for (final m in token.allMatches(xml)) {
    final s = m.group(0)!;
    if (m.group(1) != null) {
      b.write(_xmlUnescape(m.group(1)!));
    } else if (s.startsWith('</')) {
      b.writeln();
    } else if (s.startsWith('<$tab')) {
      b.write('\t');
    } else {
      b.writeln();
    }
  }
  return b.toString();
}

String _xmlUnescape(String s) => s
    .replaceAllMapped(
      RegExp(r'&#(x?)([0-9a-fA-F]+);'),
      (m) => String.fromCharCode(
        int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16),
      ),
    )
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

/// Text of a web page: scripts and styles dropped, blocks on their own
/// lines.
String htmlText(String html) => _xmlUnescape(
  html
      .replaceAll(
        RegExp(
          r'<(script|style)[^>]*>.*?</\1>',
          dotAll: true,
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(
        RegExp(r'<(br|/p|/div|/li|/tr|/h\d)[^>]*>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]+>'), ''),
);

/// Trims lines, keeps at most one blank line in a row.
String tidyText(String text) {
  final out = <String>[];
  for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.replaceAll(RegExp(r'[ \u00A0]+'), ' ').trimRight();
    if (line.trim().isEmpty && (out.isEmpty || out.last.isEmpty)) continue;
    out.add(line.trim().isEmpty ? '' : line);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}
