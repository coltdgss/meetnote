import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../brand.dart';
import 'docx.dart';
import 'export_mark.dart';

/// Font files for one PDF: a main font with its bold, and fallbacks for
/// scripts the main font lacks (Japanese, Korean, Chinese). Kept as bytes so
/// the PDF can be laid out on another isolate.
class PdfFonts {
  const PdfFonts({this.base, this.bold, this.fallback = const []});
  final ByteData? base;
  final ByteData? bold;
  final List<ByteData> fallback;

  /// Built-in fonts that only cover basic Latin, for tests.
  factory PdfFonts.builtIn() => const PdfFonts();

  static const _gstatic = 'https://fonts.gstatic.com/s';
  static const _urls = {
    'NotoSans-Regular':
        '$_gstatic/notosans/v36/o-0mIpQlx3QUlC5A4PNB6Ryti20_6n1iPHjcz6L1SoM-jCpoiyD9A99d41P6zHtY.ttf',
    'NotoSans-Bold':
        '$_gstatic/notosans/v36/o-0mIpQlx3QUlC5A4PNB6Ryti20_6n1iPHjcz6L1SoM-jCpoiyAaBN9d41P6zHtY.ttf',
    'NotoSansJP-Regular':
        '$_gstatic/notosansjp/v53/-F6jfjtqLzI2JPCgQBnw7HFyzSD-AsregP8VFBEj75vY0rw-oME.ttf',
    'NotoSansKR-Regular':
        '$_gstatic/notosanskr/v36/PbyxFmXiEBPT4ITbgNA5Cgms3VYcOA-vvnIzzuoyeLTq8H4hfeE.ttf',
    'NotoSansTC-Regular':
        '$_gstatic/notosanstc/v36/-nFuOG829Oofr2wohFbTp9ifNAn722rq0MXz76Cy_CpOtma3uNQ.ttf',
  };

  /// Loads the fonts [text] needs, downloading each the first time (Noto
  /// fonts from Google Fonts) and keeping it for next time.
  /// [preferJapanese] picks Japanese shapes for Chinese characters.
  static Future<PdfFonts> forText(
    String text, {
    bool preferJapanese = false,
  }) async {
    final names = fontsFor(text, preferJapanese: preferJapanese);
    final fonts = await Future.wait(names.map(_load));
    return PdfFonts(base: fonts[0], bold: fonts[1], fallback: fonts.sublist(2));
  }

  static Future<ByteData> _load(String name) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}fonts',
    );
    final f = File('${dir.path}${Platform.pathSeparator}$name.ttf');
    if (!await f.exists() || await f.length() < 1000) {
      final r = await http
          .get(Uri.parse(_urls[name]!))
          .timeout(const Duration(minutes: 2));
      if (r.statusCode != 200 || r.bodyBytes.length < 1000) {
        throw HttpException('font $name: HTTP ${r.statusCode}');
      }
      await dir.create(recursive: true);
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(r.bodyBytes, flush: true);
      await tmp.rename(f.path);
    }
    return ByteData.sublistView(await f.readAsBytes());
  }
}

final _kana = RegExp(r'[぀-ヿ]');
final _hangul = RegExp(r'[가-힯ᄀ-ᇿ㄰-㆏]');

/// Everyday Chinese characters that Japanese does not use: a text with them
/// and kana is in both languages.
final _chinese = RegExp(r'[這們說為沒還麼嗎您啟]');
final _han = RegExp(r'[㐀-鿿豈-﫿]');

/// Names of the fonts a PDF of [text] needs: the main font and its bold,
/// then one fallback per script found (Japanese, Korean, Chinese).
List<String> fontsFor(String text, {bool preferJapanese = false}) {
  final kana = _kana.hasMatch(text);
  return [
    'NotoSans-Regular',
    'NotoSans-Bold',
    if (kana || (preferJapanese && _han.hasMatch(text))) 'NotoSansJP-Regular',
    if (_hangul.hasMatch(text)) 'NotoSansKR-Regular',
    if (kana ? _chinese.hasMatch(text) : !preferJapanese && _han.hasMatch(text))
      'NotoSansTC-Regular',
  ];
}

/// The report as a PDF, with the fonts its text needs, laid out on another
/// isolate so the screen does not freeze on a long transcript.
Future<Uint8List> reportPdf(
  String markdown, {
  String title = '',
  bool preferJapanese = false,
  bool compact = false,
}) async {
  // Settings are not loaded on the other isolate: read the mark here.
  final mark = exportMarkOn;
  final fonts = await PdfFonts.forText(
    markdown,
    preferJapanese: preferJapanese,
  );
  return Isolate.run(
    () => markdownToPdf(
      markdown,
      fonts: fonts,
      title: title,
      compact: compact,
      mark: mark,
    ),
  );
}

/// A PDF made from the app's Markdown report: #/## headings, "- " list
/// items, **bold**, _italic_ lines, "---" and pipe tables, on A4 pages with
/// page numbers. [compact] sets smaller text, for a report meant to fit on
/// one or two pages. [mark] prints the MeetNote mark behind each page.
Future<Uint8List> markdownToPdf(
  String markdown, {
  required PdfFonts fonts,
  String title = '',
  bool compact = false,
  bool mark = false,
}) {
  final body = compact ? 9.0 : 10.5;
  final lead = compact ? 0.0 : 2.0;
  pw.Font ttf(ByteData d) => pw.Font.ttf(d);
  final base = fonts.base == null ? pw.Font.helvetica() : ttf(fonts.base!);
  final bold = fonts.bold == null ? pw.Font.helveticaBold() : ttf(fonts.bold!);
  final theme = pw.ThemeData.withFont(
    base: base,
    bold: bold,
    italic: base,
    boldItalic: bold,
    fontFallback: [for (final f in fonts.fallback) ttf(f)],
  );
  final doc = pw.Document(title: title, creator: Brand.name, theme: theme);
  final blocks = <pw.Widget>[];
  final lines = const LineSplitter().convert(markdown);
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trimRight();
    if (line.isEmpty) continue;
    if (line.startsWith('|')) {
      final rows = <String>[];
      while (i < lines.length && lines[i].startsWith('|')) {
        rows.add(lines[i++]);
      }
      i--;
      blocks.add(_pdfTable(rows, body, lead));
    } else if (line == '---') {
      blocks.add(pw.Divider(color: PdfColors.grey400));
    } else if (line.startsWith('# ')) {
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: _rich(line.substring(2), size: compact ? 16 : 20, bold: true),
        ),
      );
    } else if (line.startsWith('## ')) {
      blocks.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(top: compact ? 8 : 12, bottom: 4),
          child: _rich(
            line.substring(3),
            size: compact ? 12 : 14,
            bold: true,
            color: PdfColor.fromInt(0xff1f4e79),
          ),
        ),
      );
    } else if (line.startsWith('- ')) {
      blocks.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(left: 10, bottom: compact ? 1 : 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 10,
                child: pw.Text('•', style: pw.TextStyle(fontSize: body)),
              ),
              pw.Expanded(
                child: _rich(line.substring(2), size: body, lead: lead),
              ),
            ],
          ),
        ),
      );
    } else {
      blocks.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(bottom: compact ? 2 : 4),
          child: _rich(line, size: body, lead: lead),
        ),
      );
    }
  }
  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.all(compact ? 40 : 48),
        theme: theme,
        buildBackground: mark ? (_) => _pdfMark(bold) : null,
      ),
      maxPages: 2000,
      footer: (c) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          if (mark) _siteLink() else pw.SizedBox(),
          pw.Text(
            '${c.pageNumber}/${c.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ],
      ),
      build: (_) => blocks,
    ),
  );
  return doc.save();
}

/// "MeetNote · wtemple.app" at the foot of the page; a tap opens the site.
pw.Widget _siteLink() => pw.UrlLink(
  destination: Brand.siteUrl,
  child: pw.Padding(
    // Room for a finger.
    padding: const pw.EdgeInsets.symmetric(vertical: 6),
    child: pw.RichText(
      text: const pw.TextSpan(
        style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        children: [
          pw.TextSpan(text: '${Brand.name} · '),
          pw.TextSpan(
            text: Brand.site,
            style: pw.TextStyle(
              color: PdfColor.fromInt(0xff7e2a8e),
              decoration: pw.TextDecoration.underline,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The MeetNote mark: pale letters across the page, light enough to read
/// the text over them, also in print.
pw.Widget _pdfMark(pw.Font font) => pw.FullPage(
  ignoreMargins: true,
  child: pw.Center(
    child: pw.Transform.rotateBox(
      angle: .9,
      child: pw.Text(
        Brand.name,
        style: pw.TextStyle(
          font: font,
          fontSize: 96,
          color: const PdfColor.fromInt(0xffeeeaf0),
        ),
      ),
    ),
  ),
);

/// A pipe table over the full width, with a light grey header that is
/// repeated when the table goes on to the next page.
pw.Widget _pdfTable(List<String> lines, double size, double lead) {
  List<int>? shares;
  final rows = <List<String>>[];
  for (final line in lines) {
    if (isTableRule(line)) {
      shares = tableShares(line);
      continue;
    }
    final cells = line.trim().split('|');
    rows.add([
      for (final c in cells.sublist(
        1,
        cells.length - (cells.last.trim().isEmpty ? 1 : 0),
      ))
        c.trim(),
    ]);
  }
  final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey500, width: .5),
      columnWidths: {
        for (var c = 0; c < cols; c++)
          c: pw.FlexColumnWidth(
            shares != null && c < shares.length ? shares[c].toDouble() : 1,
          ),
      },
      children: [
        for (final (r, row) in rows.indexed)
          pw.TableRow(
            repeat: r == 0,
            decoration: r == 0
                ? const pw.BoxDecoration(color: PdfColors.grey200)
                : null,
            children: [
              for (var c = 0; c < cols; c++)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 3,
                  ),
                  child: _rich(
                    c < row.length ? row[c] : '',
                    size: size,
                    lead: lead,
                    bold: r == 0,
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}

/// One paragraph; **bold** parts are bold and a line wrapped in
/// _underscores_ is grey (the fonts have no italic).
pw.Widget _rich(
  String text, {
  double size = 10.5,
  double lead = 2,
  bool bold = false,
  PdfColor? color,
}) {
  var t = text;
  var muted = false;
  if (t.length > 2 && t.startsWith('_') && t.endsWith('_')) {
    muted = true;
    t = t.substring(1, t.length - 1).trimRight();
  }
  final spans = <pw.TextSpan>[];
  for (final (i, part) in t.split('**').indexed) {
    if (part.isEmpty) continue;
    spans.add(
      pw.TextSpan(
        text: part,
        style: pw.TextStyle(
          fontWeight: bold || i.isOdd ? pw.FontWeight.bold : null,
        ),
      ),
    );
  }
  return pw.RichText(
    text: pw.TextSpan(
      style: pw.TextStyle(
        fontSize: muted ? size - 1.5 : size,
        color: muted ? PdfColors.grey700 : color,
        lineSpacing: lead,
      ),
      children: spans,
    ),
  );
}
