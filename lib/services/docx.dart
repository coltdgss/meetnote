import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A Word document (.docx) made from the app's Markdown report, so the
/// minutes open in Word, Google Docs or WPS with real headings and lists.
/// Handles what the report uses: #/## headings, "- " list items, **bold**,
/// _italic_ lines, "---" and pipe tables ("| a | b |", first row is the
/// header, a "|---|" row under it is skipped).
Uint8List markdownToDocx(String markdown, {String title = ''}) {
  final body = StringBuffer();
  final lines = const LineSplitter().convert(markdown);
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trimRight();
    if (line.isEmpty) continue;
    if (line.startsWith('|')) {
      final rows = <List<String>>[];
      while (i < lines.length && lines[i].trimRight().startsWith('|')) {
        final r = lines[i].trim();
        i++;
        if (RegExp(r'^\|[\s:|-]+\|$').hasMatch(r)) continue;
        final inner = r.endsWith('|') && r.length > 1
            ? r.substring(1, r.length - 1)
            : r.substring(1);
        rows.add([for (final c in inner.split('|')) c.trim()]);
      }
      i--;
      body.write(_table(rows));
    } else if (line == '---') {
      body.write(_para('', style: 'Rule'));
    } else if (line.startsWith('# ')) {
      body.write(_para(line.substring(2), style: 'Title'));
    } else if (line.startsWith('## ')) {
      body.write(_para(line.substring(3), style: 'Heading1'));
    } else if (line.startsWith('- ')) {
      body.write(_para('• ${line.substring(2)}', style: 'ListBullet'));
    } else {
      body.write(_para(line));
    }
  }
  final doc =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="$_w"><w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>';
  final a = Archive()
    ..addFile(ArchiveFile.string('[Content_Types].xml', _contentTypes))
    ..addFile(ArchiveFile.string('_rels/.rels', _rels))
    ..addFile(ArchiveFile.string('word/_rels/document.xml.rels', _docRels))
    ..addFile(ArchiveFile.string('word/styles.xml', _styles))
    ..addFile(ArchiveFile.string('docProps/core.xml', _core(title)))
    ..addFile(ArchiveFile.string('word/document.xml', doc));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// One paragraph; **bold** parts become bold runs and a line wrapped in
/// _underscores_ is italic.
String _para(String text, {String? style}) {
  final b = StringBuffer('<w:p>');
  if (style != null) b.write('<w:pPr><w:pStyle w:val="$style"/></w:pPr>');
  var italic = false;
  var t = text;
  if (t.length > 2 && t.startsWith('_') && t.endsWith('_')) {
    italic = true;
    t = t.substring(1, t.length - 1).trimRight();
  }
  final parts = t.split('**');
  for (final (i, part) in parts.indexed) {
    if (part.isEmpty) continue;
    final bold = i.isOdd;
    b.write('<w:r>');
    if (bold || italic) {
      b.write(
        '<w:rPr>${bold ? '<w:b/>' : ''}${italic ? '<w:i/>' : ''}</w:rPr>',
      );
    }
    b.write('<w:t xml:space="preserve">${_esc(part)}</w:t></w:r>');
  }
  b.write('</w:p>');
  return b.toString();
}

/// A table with borders; the first row is the shaded, bold header.
String _table(List<List<String>> rows) {
  if (rows.isEmpty) return '';
  final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
  // Shares of the page: a narrow check-mark column (and the priority
  // after it) for checklists; three-column tables give the last column,
  // where the details go, the most room.
  const width = 9638;
  final narrow = rows.first.first.length <= 1;
  final List<int> widths;
  if (narrow && cols == 5) {
    const rest = width - 500 - 900;
    widths = [500, 900, rest * 6 ~/ 10, rest * 2 ~/ 10, rest * 2 ~/ 10];
  } else if (cols == 3) {
    widths = [width * 22 ~/ 100, width * 30 ~/ 100, width * 48 ~/ 100];
  } else {
    widths = List.filled(cols, width ~/ cols);
  }
  int w(int c) => widths[c];
  const border = 'w:val="single" w:sz="4" w:space="0" w:color="999999"';
  final b = StringBuffer(
    '<w:tbl><w:tblPr><w:tblW w:w="$width" w:type="dxa"/>'
    '<w:tblBorders><w:top $border/><w:left $border/><w:bottom $border/>'
    '<w:right $border/><w:insideH $border/><w:insideV $border/></w:tblBorders>'
    '<w:tblLayout w:type="fixed"/>'
    '<w:tblCellMar><w:left w:w="80" w:type="dxa"/><w:right w:w="80" w:type="dxa"/></w:tblCellMar>'
    '</w:tblPr><w:tblGrid>',
  );
  for (var c = 0; c < cols; c++) {
    b.write('<w:gridCol w:w="${w(c)}"/>');
  }
  b.write('</w:tblGrid>');
  for (final (r, row) in rows.indexed) {
    b.write('<w:tr>');
    if (r == 0) b.write('<w:trPr><w:tblHeader/></w:trPr>');
    for (var c = 0; c < cols; c++) {
      final text = c < row.length ? row[c] : '';
      b.write('<w:tc><w:tcPr><w:tcW w:w="${w(c)}" w:type="dxa"/>');
      if (r == 0) {
        b.write('<w:shd w:val="clear" w:color="auto" w:fill="DCE6F1"/>');
      }
      b.write('</w:tcPr>');
      b.write(
        _para(r == 0 && text.isNotEmpty ? '**$text**' : text, style: 'Cell'),
      );
      b.write('</w:tc>');
    }
    b.write('</w:tr>');
  }
  b.write('</w:tbl>${_para('')}');
  return b.toString();
}

String _core(String title) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/">'
    '<dc:title>${_esc(title)}</dc:title><dc:creator>MeetNote</dc:creator>'
    '</cp:coreProperties>';

const _contentTypes =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
    '</Types>';

const _rels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
    '</Relationships>';

const _docRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>';

const _styles =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:styles xmlns:w="$_w">'
    '<w:docDefaults><w:rPrDefault><w:rPr>'
    '<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial" w:eastAsia="Yu Gothic"/>'
    '<w:sz w:val="22"/><w:lang w:val="vi-VN" w:eastAsia="ja-JP"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
    '</w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
    '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:spacing w:after="240"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3A5F"/><w:sz w:val="40"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:keepNext/><w:spacing w:before="240" w:after="120"/><w:outlineLvl w:val="0"/></w:pPr>'
    '<w:rPr><w:b/><w:color w:val="1F3A5F"/><w:sz w:val="28"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="ListBullet"><w:name w:val="List Bullet"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:spacing w:after="60"/><w:ind w:left="360" w:hanging="240"/></w:pPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Cell"><w:name w:val="Table Cell"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:spacing w:before="40" w:after="40" w:line="240" w:lineRule="auto"/></w:pPr><w:rPr><w:sz w:val="18"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Rule"><w:name w:val="Rule"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="BBBBBB"/></w:pBdr></w:pPr></w:style>'
    '</w:styles>';
