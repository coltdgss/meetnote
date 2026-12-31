import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/export_mark.dart';
import 'package:meetnote/services/pdf_export.dart';
import 'package:meetnote/settings.dart';

/// The MeetNote mark on Word and PDF files, and who may turn it off.
void main() {
  final may = mayHideExportMark;
  tearDown(() {
    mayHideExportMark = may;
    Settings.instance.exportMark = true;
  });

  test('without a paid plan the mark stays, whatever the setting', () {
    Settings.instance.exportMark = false;
    mayHideExportMark = () => false;
    expect(exportMarkOn, isTrue);
    mayHideExportMark = () => true;
    expect(exportMarkOn, isFalse);
    Settings.instance.exportMark = true;
    expect(exportMarkOn, isTrue);
  });

  test('a Word file has the mark on every page, or no trace of it', () {
    Map<String, String> parts({required bool mark}) => {
      for (final f in ZipDecoder().decodeBytes(
        markdownToDocx('# T\n\nx', title: 'T', mark: mark),
      ))
        f.name: utf8.decode(f.content as List<int>),
    };
    final on = parts(mark: true);
    expect(on['word/header1.xml'], contains('string="MeetNote"'));
    expect(on['word/footer1.xml'], contains('https://wtemple.app'));
    expect(on['word/document.xml'], contains('r:id="rId3"'));
    expect(on['word/_rels/document.xml.rels'], contains('header1.xml'));
    expect(on['[Content_Types].xml'], contains('header1.xml'));
    final off = parts(mark: false);
    expect(off['word/footer1.xml'], isNot(contains('wtemple')));
    expect(off.containsKey('word/header1.xml'), isFalse);
    expect(off['word/document.xml'], isNot(contains('headerReference')));
    expect(off['[Content_Types].xml'], isNot(contains('header1.xml')));
  });

  test('a PDF with the mark draws more than one without', () async {
    Future<int> size(bool mark) async => (await markdownToPdf(
      '# T\n\nx',
      fonts: PdfFonts.builtIn(),
      mark: mark,
    )).length;
    expect(await size(true), greaterThan(await size(false)));
  });

  test('the foot of a PDF links to the site, only with the mark', () async {
    Future<String> text(bool mark) async => latin1.decode(
      await markdownToPdf('# T\n\nx', fonts: PdfFonts.builtIn(), mark: mark),
    );
    expect(await text(true), contains('https://wtemple.app'));
    expect(await text(false), isNot(contains('wtemple')));
  });

  test('the text of a report loses the name lines with the mark', () {
    final m = Meeting(
      id: 'a',
      title: 'T',
      createdAt: DateTime(2026),
      audioFile: 'a.ogg',
    );
    expect(meetingMarkdown(m), contains('©coltdgss'));
    Settings.instance.exportMark = false;
    mayHideExportMark = () => true;
    expect(meetingMarkdown(m), isNot(contains('coltdgss')));
  });
}
