import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../brand.dart';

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
    if (!kana && !preferJapanese && _han.hasMatch(text)) 'NotoSansTC-Regular',
  ];
}

/// The report as a PDF, with the fonts its text needs, laid out on another
/// isolate so the screen does not freeze on a long transcript.
Future<Uint8List> reportPdf(
  String markdown, {
  String title = '',
  bool preferJapanese = false,
}) async {
  final fonts = await PdfFonts.forText(
    markdown,
    preferJapanese: preferJapanese,
  );
  return Isolate.run(() => markdownToPdf(markdown, fonts: fonts, title: title));
}

/// A PDF made from the app's Markdown report: #/## headings, "- " list
/// items, **bold**, _italic_ lines and "---", on A4 pages with page numbers.
Future<Uint8List> markdownToPdf(
  String markdown, {
  required PdfFonts fonts,
  String title = '',
}) {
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
  for (final raw in const LineSplitter().convert(markdown)) {
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    if (line == '---') {
      blocks.add(pw.Divider(color: PdfColors.grey400));
    } else if (line.startsWith('# ')) {
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: _rich(line.substring(2), size: 20, bold: true),
        ),
      );
    } else if (line.startsWith('## ')) {
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 12, bottom: 4),
          child: _rich(
            line.substring(3),
            size: 14,
            bold: true,
            color: PdfColor.fromInt(0xff1f4e79),
          ),
        ),
      );
    } else if (line.startsWith('- ')) {
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 10, bottom: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(width: 10, child: pw.Text('•')),
              pw.Expanded(child: _rich(line.substring(2))),
            ],
          ),
        ),
      );
    } else {
      blocks.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: _rich(line),
        ),
      );
    }
  }
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(48),
      maxPages: 2000,
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '${c.pageNumber}/${c.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      ),
      build: (_) => blocks,
    ),
  );
  return doc.save();
}

/// One paragraph; **bold** parts are bold and a line wrapped in
/// _underscores_ is grey (the fonts have no italic).
pw.Widget _rich(
  String text, {
  double size = 10.5,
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
        lineSpacing: 2,
      ),
      children: spans,
    ),
  );
}
