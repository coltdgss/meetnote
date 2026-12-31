import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/export.dart';
import 'package:meetnote_lite/i18n.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/store.dart';

void main() {
  final m = Meeting(
    id: '1',
    folder: '/tmp/x',
    name: 'Họp tuần',
    project: 'Dự án A',
    created: DateTime(2026, 12, 14, 9, 5),
    durationSec: 3725,
    speakerNames: {1: 'Lan'},
  );
  final segs = [
    Segment(start: 1.5, end: 4.25, text: 'Xin chào mọi người.', speaker: 1),
    Segment(start: 5, end: 7, text: 'Bắt đầu nhé.', speaker: 2),
  ];

  test('folder name has date, name, project, duration and language', () {
    expect(Store.folderName(m), '2026-12-14_0905_Họp-tuần_Dự-án-A_1h02_vi');
  });

  test('clock formats hours and millis', () {
    expect(clock(3725), '1:02:05');
    expect(clock(1.5, millis: true), '00:01.500');
  });

  test('SRT uses comma millis and speaker names', () {
    I18n.setForTest({'speaker.n': 'Người {n}'});
    final srt = toSrt(m, segs);
    expect(srt, contains('00:00:01,500 --> 00:00:04,250'));
    expect(srt, contains('Lan: Xin chào mọi người.'));
    expect(srt, contains('Người 2: Bắt đầu nhé.'));
  });

  test('DOCX is a zip with a document part', () {
    final bytes = toDocx(m, segs);
    expect(bytes.sublist(0, 2), [0x50, 0x4b]);
  });
}
