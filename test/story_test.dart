import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/story.dart';

Meeting _meeting(Map<String, dynamic>? analysis, {int lines = 10}) => Meeting(
  id: 'a',
  title: '# Kế hoạch ra mắt',
  createdAt: DateTime(2026, 12, 9, 10),
  audioFile: 'a.m4a',
  durationSec: 600,
  segments: [
    for (var i = 0; i < lines; i++)
      Segment(
        speaker: i.isEven ? 'A' : 'B',
        text: 'câu số ${i + 1}',
        start: i * 10.0,
        end: i * 10.0 + 9,
      ),
  ],
  analysis: analysis,
);

void main() {
  test('every line lands in exactly one part, explanation first', () {
    final m = _meeting({
      'overview': {
        'goal': 'Chốt kế hoạch thử nghiệm',
        'storyline': [
          {'start_seg': 3, 'end_seg': 5, 'what': 'Nêu vấn đề giá', 'link': ''},
          {
            'start_seg': 7,
            'end_seg': 10,
            'what': 'Chốt thử ở Osaka',
            'link': 'Giải quyết vấn đề giá ở phần trước',
          },
        ],
        'outcome': 'Thử ở Osaka từ 10/1',
      },
      'topics': [
        {
          'title': 'Giá bán',
          'start_seg': 2,
          'end_seg': 6,
          'points': ['Giá 500 yên'],
        },
        {'title': 'Nơi thử', 'start_seg': 7, 'end_seg': 10, 'points': []},
      ],
      'decisions': [
        {'text': 'Bắt đầu 10/1', 'seg': 8, 'status': 'final'},
        {'text': 'Bắt đầu 1/12', 'seg': 4, 'status': 'changed'},
      ],
      'action_items': [
        {'task': 'Chọn cửa hàng', 'owner': 'Tanaka', 'seg': 9},
      ],
    });
    final parts = storyParts(m);
    expect(parts.length, 2);
    // The first part starts at the top, the second right after it; the
    // last runs to the end of the transcript.
    expect((parts[0].first, parts[0].last), (0, 5));
    expect((parts[1].first, parts[1].last), (6, 9));
    expect(parts[0].title, 'Giá bán');
    expect(parts[1].title, 'Nơi thử');
    expect(parts[0].points, ['Giá 500 yên']);
    expect(parts[0].decisions, isEmpty);
    expect(parts[1].decisions, ['Bắt đầu 10/1']);
    expect(parts[1].tasks, ['Chọn cửa hàng · Tanaka']);

    final md = storyMarkdown(m);
    for (var i = 1; i <= 10; i++) {
      expect(RegExp('câu số $i\\b').allMatches(md).length, 1, reason: '$i');
    }
    final explain = md.indexOf('Chốt thử ở Osaka');
    final words = md.indexOf('câu số 7');
    expect(explain, greaterThan(md.indexOf('câu số 6')));
    expect(words, greaterThan(explain));
    expect(md, contains('Giải quyết vấn đề giá ở phần trước'));
    expect(md, contains('Thử ở Osaka từ 10/1'));
    expect(md, isNot(contains('1/12')));
    expect(markdownToDocx(md, title: 'x'), isNotEmpty);
  });

  test('timeline is used when there is no storyline', () {
    final parts = storyParts(
      _meeting({
        'timeline': [
          {'start_seg': 6, 'end_seg': 10, 'topic': 'Sau', 'summary': 'B'},
          {'start_seg': 1, 'end_seg': 5, 'topic': 'Trước', 'summary': 'A'},
        ],
      }),
    );
    expect([for (final p in parts) p.title], ['Trước', 'Sau']);
    expect([for (final p in parts) p.explain], ['A', 'B']);
    expect(parts.last.last, 9);
  });

  test('parts past an edited, shorter transcript are dropped', () {
    final parts = storyParts(
      _meeting({
        'timeline': [
          {'start_seg': 1, 'end_seg': 3, 'topic': 'Một', 'summary': ''},
          {'start_seg': 20, 'end_seg': 30, 'topic': 'Mất', 'summary': ''},
        ],
      }, lines: 4),
    );
    expect(parts.length, 1);
    expect((parts[0].first, parts[0].last), (0, 3));
  });

  test('no analysis: the whole transcript is one part', () {
    final m = _meeting(null, lines: 3);
    final parts = storyParts(m);
    expect(parts.length, 1);
    expect((parts[0].first, parts[0].last), (0, 2));
    expect(storyMarkdown(m), contains('câu số 3'));
  });
}
