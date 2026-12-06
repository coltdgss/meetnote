import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/brand.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/export.dart';

Meeting _meeting() => Meeting(
  id: '1',
  title: 'Test',
  createdAt: DateTime(2026, 12, 5),
  audioFile: 'audio.m4a',
  segments: [
    Segment(speaker: 'B', text: 'xin chào', start: 0, end: 10),
    Segment(speaker: 'A', text: '田中です', start: 10, end: 40),
    Segment(speaker: 'B', text: 'ok', start: 40, end: 50),
  ],
  speakerNames: {'B': 'Nguyễn Lan'},
  speakerGuesses: {'A': '田中'},
);

void main() {
  test('speakers in order of first appearance with talk time', () {
    final s = meetingSpeakers(_meeting());
    expect(s.map((x) => x.label), ['B', 'A']);
    expect(s[0].seconds, 20);
    expect(s[1].seconds, 30);
    expect(s[0].lines, 2);
  });

  test('display names, guesses and initials', () {
    final s = meetingSpeakers(_meeting());
    expect(s[0].display, 'Nguyễn Lan');
    expect(s[0].initials, 'NL');
    expect(s[1].display, '田中?');
    expect(s[1].initials, '田');
  });

  test('initials skip brackets and keep CJK names to one character', () {
    expect(initialsOf('田中 (Tanaka)'), '田');
    expect(initialsOf('(Lan) Nguyễn'), 'LN');
    expect(initialsOf('  '), '?');
  });

  test('analysis speaker text maps to a speaker', () {
    final s = meetingSpeakers(_meeting());
    expect(speakerFor(s, 'nguyễn lan')?.label, 'B');
    expect(speakerFor(s, '田中')?.label, 'A');
    expect(speakerFor(s, 'A')?.label, 'A');
    expect(speakerFor(s, 'Minh'), isNull);
  });

  test('exported report ends with the watermark', () {
    final md = meetingMarkdown(_meeting()).trim();
    expect(md, contains('©coltdgss_'));
    expect(
      md,
      endsWith(
        '_Phát triển bởi Nguyễn Văn Trung / Email: decode9.0525@gmail.com_',
      ),
    );
  });
}
