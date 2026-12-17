import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/export.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/store.dart';
import 'package:meetnote_lite/transcriber.dart';

/// Changing the meeting language while recording.
void main() {
  Meeting meeting() => Meeting(
        id: '1',
        folder: '/tmp/x',
        name: 'Họp',
        created: DateTime(2026, 12, 14, 9, 5),
        durationSec: 600,
      );

  test('language at a time follows the switches', () {
    final m = meeting()
      ..switchLanguage(60, 'ja')
      ..switchLanguage(120, 'vi')
      ..switchLanguage(120.5, 'vi'); // already vi: ignored
    expect(m.langSwitches.length, 2);
    expect(m.languageAt(0), 'vi');
    expect(m.languageAt(59.9), 'vi');
    expect(m.languageAt(60), 'ja');
    expect(m.languageAt(119), 'ja');
    expect(m.languageAt(500), 'vi');
    expect(m.languagesUsed, ['vi', 'ja']);
    expect(m.multiLanguage, isTrue);
  });

  test('old one-language meetings load and save as before', () {
    final j = meeting().toJson();
    expect(j.containsKey('langSwitches'), isFalse);
    final back = Meeting.fromJson('/tmp/x', j);
    expect(back.langSwitches, isEmpty);
    expect(back.languagesUsed, ['vi']);
    final seg = Segment.fromJson({'start': 1, 'end': 2, 'text': 'a', 'speaker': 0});
    expect(seg.lang, '');
    expect(seg.toJson().containsKey('lang'), isFalse);
  });

  test('switches survive saving', () {
    final m = meeting()..switchLanguage(30, 'ja');
    final back = Meeting.fromJson('/tmp/x', m.toJson());
    expect(back.languageAt(31), 'ja');
  });

  test('file name lists every language', () {
    final m = meeting()..switchLanguage(30, 'ja');
    expect(Store.folderName(m), '2026-12-14_0905_Họp_10m_vi-ja');
  });

  test('exports label each change of language', () {
    final m = meeting()..switchLanguage(30, 'ja');
    final segs = [
      Segment(start: 1, end: 3, text: 'Xin chào', lang: 'vi'),
      Segment(start: 31, end: 33, text: 'こんにちは', lang: 'ja'),
      Segment(start: 34, end: 35, text: 'よろしく', lang: 'ja'),
    ];
    expect(langMarks(m, segs), ['vi', 'ja', null]);
    final txt = toTxt(m, segs);
    expect(txt, contains('— Tiếng Việt —'));
    expect(txt, contains('— 日本語 —'));
    expect(toSrt(m, segs), contains('[JA] こんにちは'));
  });

  test('one-language transcripts get no labels', () {
    final m = meeting();
    final segs = [Segment(start: 1, end: 3, text: 'Xin chào')];
    expect(langMarks(m, segs), [null]);
    expect(toTxt(m, segs), isNot(contains('—')));
  });

  test('lines in different languages are not joined', () {
    final segs = TranscribeJob.assembleForTest([
      (1.0, 2.0, 'Xin chào', 'vi'),
      (2.1, 3.0, 'こんにちは', 'ja'),
      (3.1, 4.0, 'よろしく', 'ja'),
    ]);
    expect(segs.length, 2);
    expect(segs[1].text, 'こんにちは よろしく');
    expect(segs[1].lang, 'ja');
  });
}
