import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../brand.dart';
import 'export_mark.dart';

/// A Word document (.docx) made from the app's Markdown report, so the
/// minutes open in Word, Google Docs or WPS with real headings and lists.
/// Handles what the report uses: #/## headings, "- " list items, **bold**,
/// _italic_ lines, "---" and pipe tables ("| a | b |", first row is the
/// header; a "|---|" row under it is not printed, and gives the columns
/// their widths when its cells differ in length, see [tableShares]).
///
/// [compact] is for documents made of tables: narrower margins (1.5 cm),
/// a smaller title and no blank line after each table, so more fits on a
/// page. [mark] puts the MeetNote mark behind each page (when left out: as
/// the user's plan and settings say).
Uint8List markdownToDocx(
  String markdown, {
  String title = '',
  bool compact = false,
  bool? mark,
}) {
  final marked = mark ?? exportMarkOn;
  final margin = compact ? 850 : 1134;
  final width = 11906 - 2 * margin;
  final body = StringBuffer();
  final lines = const LineSplitter().convert(markdown);
  // Compact tables have no blank line after them: the text that follows
  // gets a little room instead.
  var afterTable = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trimRight();
    if (line.isEmpty) continue;
    if (line.startsWith('|')) {
      final rows = <List<String>>[];
      List<int>? shares;
      while (i < lines.length && lines[i].trimRight().startsWith('|')) {
        final r = lines[i].trim();
        i++;
        if (isTableRule(r)) {
          shares = tableShares(r);
          continue;
        }
        final inner = r.endsWith('|') && r.length > 1
            ? r.substring(1, r.length - 1)
            : r.substring(1);
        rows.add([for (final c in inner.split('|')) c.trim()]);
      }
      i--;
      body.write(_table(rows, width, gap: !compact, shares: shares));
      afterTable = compact;
      continue;
    } else if (line == '---') {
      body.write(_para('', style: 'Rule'));
    } else if (line.startsWith('# ')) {
      body.write(_para(line.substring(2), style: 'Title'));
    } else if (line.startsWith('## ')) {
      body.write(_para(line.substring(3), style: 'Heading1'));
    } else if (line.startsWith('- ')) {
      body.write(_para('• ${line.substring(2)}', style: 'ListBullet'));
    } else {
      body.write(_para(line, before: afterTable ? 160 : null));
    }
    afterTable = false;
  }
  final doc =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="$_w" xmlns:r="$_r"><w:body>$body'
      '<w:sectPr>${marked ? '<w:headerReference w:type="default" r:id="rId3"/>' : ''}'
      '<w:footerReference w:type="default" r:id="rId2"/>'
      '<w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="$margin" w:right="$margin" w:bottom="$margin" w:left="$margin" w:header="567" w:footer="567" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>';
  final a = Archive()
    ..addFile(
      ArchiveFile.string(
        '[Content_Types].xml',
        marked
            ? _contentTypes.replaceFirst('</Types>', '$_headerType</Types>')
            : _contentTypes,
      ),
    )
    ..addFile(ArchiveFile.string('_rels/.rels', _rels))
    ..addFile(
      ArchiveFile.string(
        'word/_rels/document.xml.rels',
        marked
            ? _docRels.replaceFirst(
                '</Relationships>',
                '$_headerRel</Relationships>',
              )
            : _docRels,
      ),
    )
    ..addFile(
      ArchiveFile.string('word/styles.xml', compact ? _compactStyles : _styles),
    )
    ..addFile(ArchiveFile.string('docProps/core.xml', _core(title)))
    ..addFile(
      ArchiveFile.string('word/footer1.xml', _footer(title, width, marked)),
    )
    ..addFile(ArchiveFile.string('word/document.xml', doc));
  if (marked) a.addFile(ArchiveFile.string('word/header1.xml', _markHeader));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

const _w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _r =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

/// Footer on every page: the title on the left, "page / pages" on the
/// right, so printed pages stay in order and say what they belong to. With
/// the mark, "MeetNote · wtemple.app" stands below, linked to the site.
String _footer(String title, int width, bool mark) {
  String field(String code) =>
      '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
      '<w:r><w:instrText xml:space="preserve"> $code </w:instrText></w:r>'
      '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
      '<w:r><w:t>1</w:t></w:r>'
      '<w:r><w:fldChar w:fldCharType="end"/></w:r>';
  final short = title.length > 70 ? '${title.substring(0, 70)}…' : title;
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:ftr xmlns:w="$_w"><w:p><w:pPr><w:pStyle w:val="Footer"/>'
      '<w:tabs><w:tab w:val="right" w:pos="$width"/></w:tabs></w:pPr>'
      '<w:r><w:t xml:space="preserve">${_esc(short)}</w:t></w:r>'
      '<w:r><w:tab/></w:r>${field('PAGE')}'
      '<w:r><w:t xml:space="preserve"> / </w:t></w:r>${field('NUMPAGES')}'
      '</w:p>${mark ? _siteLine : ''}</w:ftr>';
}

const _siteLine =
    '<w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr>'
    '<w:r><w:t xml:space="preserve">${Brand.name} · </w:t></w:r>'
    '<w:fldSimple w:instr=" HYPERLINK &quot;${Brand.siteUrl}&quot; ">'
    '<w:r><w:rPr><w:color w:val="7E2A8E"/><w:u w:val="single"/></w:rPr>'
    '<w:t>${Brand.site}</w:t></w:r></w:fldSimple></w:p>';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// One paragraph; **bold** parts become bold runs and a line wrapped in
/// _underscores_ is italic.
String _para(String text, {String? style, int? before}) {
  final b = StringBuffer('<w:p>');
  if (style != null || before != null) {
    b
      ..write('<w:pPr>')
      ..write(style == null ? '' : '<w:pStyle w:val="$style"/>')
      ..write(before == null ? '' : '<w:spacing w:before="$before"/>')
      ..write('</w:pPr>');
  }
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

/// The row under a table's header: "|---|---|".
bool isTableRule(String line) =>
    RegExp(r'^\|(\s*:?-+:?\s*\|)+$').hasMatch(line.trim());

/// Column widths a table asks for, as shares: "|---|------|" makes the
/// second column twice as wide. Null when all cells are the same length.
List<int>? tableShares(String rule) {
  final n = [
    for (final c in rule.trim().split('|'))
      if (c.trim().isNotEmpty) c.trim().length,
  ];
  return n.toSet().length > 1 ? n : null;
}

/// A table with borders; the first row is the shaded, bold header.
String _table(
  List<List<String>> rows,
  int width, {
  bool gap = true,
  List<int>? shares,
}) {
  if (rows.isEmpty) return '';
  final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
  // Shares of the page: a narrow check-mark column (and the priority
  // after it) for checklists; three-column tables give the last column,
  // where the details go, the most room.
  final narrow = rows.first.first.length <= 1;
  final List<int> widths;
  if (shares != null && shares.length == cols) {
    final sum = shares.reduce((a, b) => a + b);
    widths = [for (final x in shares) width * x ~/ sum];
  } else if (narrow && cols == 5) {
    final rest = width - 500 - 1150;
    widths = [500, 1150, rest * 6 ~/ 10, rest * 2 ~/ 10, rest * 2 ~/ 10];
  } else if (cols == 2) {
    // A label column (header with an empty second cell, like a details
    // block) is narrow; otherwise the first column holds the text.
    final label = rows.first.length > 1 && rows.first[1].isEmpty;
    final a = width * (label ? 22 : 75) ~/ 100;
    widths = [a, width - a];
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
    // A row stays on one page; the header row repeats on every page.
    b.write(
      r == 0
          ? '<w:trPr><w:cantSplit/><w:tblHeader/></w:trPr>'
          // A row with blank cells is for writing in (a signature):
          // give it room.
          : row.length < cols || row.any((c) => c.isEmpty)
          ? '<w:trPr><w:cantSplit/><w:trHeight w:val="640"/></w:trPr>'
          : '<w:trPr><w:cantSplit/></w:trPr>',
    );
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
  b.write(gap ? '</w:tbl>${_para('')}' : '</w:tbl>');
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
    '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
    '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
    '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
    '</Types>';

const _headerType =
    '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>';
const _headerRel =
    '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>';

/// The mark as Word's own watermark (Design > Watermark): pale letters
/// across the page, drawn in the header so every page has them.
const _markHeader =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:hdr xmlns:w="$_w" xmlns:v="urn:schemas-microsoft-com:vml" '
    'xmlns:o="urn:schemas-microsoft-com:office:office" '
    'xmlns:w10="urn:schemas-microsoft-com:office:word"><w:p><w:r><w:pict>'
    '<v:shapetype id="_x0000_t136" coordsize="21600,21600" o:spt="136" adj="10800" '
    'path="m@7,l@8,m@5,21600l@6,21600e"><v:formulas><v:f eqn="sum #0 0 10800"/>'
    '<v:f eqn="prod #0 2 1"/><v:f eqn="sum 21600 0 @1"/><v:f eqn="sum 0 0 @2"/>'
    '<v:f eqn="sum 21600 0 @3"/><v:f eqn="if @0 @3 0"/><v:f eqn="if @0 21600 @1"/>'
    '<v:f eqn="if @0 0 @2"/><v:f eqn="if @0 @4 21600"/></v:formulas>'
    '<v:path textpathok="t" o:connecttype="rect"/><v:textpath on="t" fitshape="t"/></v:shapetype>'
    '<v:shape id="PowerPlusWaterMarkObject1" o:spid="_x0000_s2049" type="#_x0000_t136" '
    'style="position:absolute;margin-left:0;margin-top:0;width:440pt;height:84pt;rotation:315;z-index:-251658752;'
    'mso-position-horizontal:center;mso-position-horizontal-relative:page;'
    'mso-position-vertical:center;mso-position-vertical-relative:page" '
    'o:allowincell="f" fillcolor="#e4dee8" stroked="f">'
    '<v:fill opacity=".6"/><v:textpath style="font-family:&quot;Arial&quot;;font-size:1pt" string="${Brand.name}"/>'
    '<w10:wrap anchorx="page" anchory="page"/></v:shape></w:pict></w:r></w:p></w:hdr>';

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
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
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
    '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:spacing w:after="0"/></w:pPr><w:rPr><w:color w:val="808080"/><w:sz w:val="16"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Cell"><w:name w:val="Table Cell"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:spacing w:before="40" w:after="40" w:line="240" w:lineRule="auto"/></w:pPr><w:rPr><w:sz w:val="18"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Rule"><w:name w:val="Rule"/><w:basedOn w:val="Normal"/>'
    '<w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="1" w:color="BBBBBB"/></w:pBdr></w:pPr></w:style>'
    '</w:styles>';

/// [_styles] with a smaller title and tighter spacing, for table documents.
final _compactStyles = _styles
    .replaceFirst(
      '<w:pPr><w:spacing w:after="240"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3A5F"/><w:sz w:val="40"/>',
      '<w:pPr><w:spacing w:after="120"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3A5F"/><w:sz w:val="32"/>',
    )
    .replaceFirst(
      '<w:spacing w:before="240" w:after="120"/><w:outlineLvl',
      '<w:spacing w:before="200" w:after="80"/><w:outlineLvl',
    )
    .replaceFirst(
      '<w:sz w:val="28"/></w:rPr></w:style>',
      '<w:sz w:val="24"/></w:rPr></w:style>',
    );
