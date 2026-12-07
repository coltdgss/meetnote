import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A Word document (.docx) made from the app's Markdown report, so the
/// minutes open in Word, Google Docs or WPS with real headings and lists.
/// Handles what the report uses: #/## headings, "- " list items, **bold**,
/// _italic_ lines and "---".
Uint8List markdownToDocx(String markdown, {String title = ''}) {
  final body = StringBuffer();
  for (final raw in const LineSplitter().convert(markdown)) {
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (line == '---') {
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
    '<w:style w:type="paragraph" w:styleId="Rule"><w:name w:val="Rule"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="BBBBBB"/></w:pBdr></w:pPr></w:style>'
    '</w:styles>';
