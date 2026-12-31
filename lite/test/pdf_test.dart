import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/export.dart';
import 'package:meetnote_lite/langs.dart';
import 'package:meetnote_lite/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('script samples for the emulator PDF check', () {
    final samples = File('android/app/src/androidTest/assets/script_samples.md')
        .readAsStringSync();
    final codes = RegExp(
      r'^- \*\*([a-z]+)\*\* ',
      multiLine: true,
    ).allMatches(samples).map((m) => m.group(1)!).toList();

    test('one sample line for every meeting language', () {
      expect(codes.toSet(), langs.map((l) => l.code).toSet());
      expect(codes.length, codes.toSet().length);
    });

    test('mixed-language lines, right-to-left and tall-script headings', () {
      expect(samples, contains('会議を始めましょう'));
      expect(samples, contains('Việt Nam يبدأ'));
      expect(samples, contains('## العنوان بالعربية'));
      expect(samples, contains('## မြန်မာ'));
    });
  });

  group('PDF uses the phone\'s text engine', () {
    const channel = MethodChannel('meetnote_lite/native');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('hands the report to Android and writes nothing itself', () async {
      MethodCall? seen;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seen = call;
        return true;
      });
      final path = '${Directory.systemTemp.path}/pdf_test_native.pdf';
      final ok = await writePdf(
        '# สวัสดี\n- مرحباً',
        path,
        preferJapanese: true,
        native: true,
      );
      expect(ok, isTrue);
      expect(seen?.method, 'markdownPdf');
      expect(seen?.arguments, {
        'markdown': '# สวัสดี\n- مرحباً',
        'path': path,
        'preferJapanese': true,
      });
    });
  });

  test('right-to-left detection by first letter', () {
    expect(startsRightToLeft('مرحباً بالجميع'), isTrue);
    expect(startsRightToLeft('  «سلام» Việt'), isTrue);
    expect(startsRightToLeft('ھەممىڭلارغا'), isTrue);
    expect(startsRightToLeft('12:30 Việt Nam مرحباً'), isFalse);
    expect(startsRightToLeft('สวัสดี'), isFalse);
    expect(startsRightToLeft(''), isFalse);
  });

  test('Word file marks right-to-left lines and sizes complex scripts', () {
    final m = Meeting(
      id: '1',
      folder: '/tmp/x',
      name: 'Họp',
      created: DateTime(2026, 12, 14, 9, 5),
      language: 'ar',
    );
    final segs = [
      Segment(start: 1, end: 2, text: 'مرحباً بالجميع', speaker: 1),
      Segment(start: 3, end: 4, text: 'Xin chào', speaker: 1),
    ];
    final zip = ZipDecoder().decodeBytes(toDocx(m, segs));
    final xml = utf8.decode(zip.findFile('word/document.xml')!.content);
    final paras = RegExp(r'<w:p>.*?</w:p>').allMatches(xml).map((e) => e[0]!);
    final ar = paras.firstWhere((p) => p.contains('مرحباً'));
    final vi = paras.firstWhere((p) => p.contains('Xin chào'));
    expect(ar, contains('<w:pPr><w:bidi/></w:pPr>'));
    expect(ar, contains('<w:rtl/>'));
    expect(vi, isNot(contains('<w:bidi/>')));
    expect(xml, contains('<w:szCs w:val="32"/>'));
    expect(xml, contains('<w:bCs/>'));
  });
}
