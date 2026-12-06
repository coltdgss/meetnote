import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/transcript_edit.dart';
import 'package:meetnote/services/verify.dart';

List<Segment> _segs() => [
  Segment(speaker: 'A', text: 'Chào mọi người.', start: 0, end: 2),
  Segment(
    speaker: 'A',
    text: 'Doanh thu quý này là 1.500 triệu, tăng 20%.',
    start: 2,
    end: 8,
  ),
  Segment(speaker: 'B', text: '賛成です。来月から始めましょう。', start: 8, end: 12),
  Segment(
    speaker: 'B',
    text: 'Lan gửi báo giá trước ngày 15 nhé.',
    start: 12,
    end: 16,
  ),
];

Map<String, dynamic> _analysis() => {
  'title': 'x',
  'summary': 'Doanh thu tăng 20%, dự kiến lãi 350 triệu.',
  'key_points': [
    {'text': 'Doanh thu 1.500 triệu, tăng 20%', 'seg': 2, 'quote': 'tăng 20%'},
    {'text': 'Lợi nhuận 30%', 'seg': 2, 'quote': 'lợi nhuận đạt 30%'},
  ],
  'decisions': [
    {'text': 'Bắt đầu từ tháng sau', 'seg': 2, 'quote': '来月から始めましょう'},
  ],
  'action_items': [
    {
      'task': 'Gửi báo giá',
      'owner': 'Lan',
      'due': 'ngày 15',
      'seg': 4,
      'quote': 'Lan gửi báo giá trước ngày 15',
    },
  ],
  'logic': {'arguments': [], 'contradictions': [], 'fallacies': []},
  'timeline': [],
};

void main() {
  test('numbers in the report must have been said', () {
    final said = transcriptNumbers(_segs());
    expect(unseenNumbers('tăng 20%, 1.500 triệu, 3 người', said), isEmpty);
    // "1,500" and "1500" are the same number as "1.500"; "500" is part of it.
    expect(unseenNumbers('1,500 và 1500 và 500', said), isEmpty);
    expect(unseenNumbers('lãi 350 triệu, ngày 15', said), ['350']);
    // Full-width digits, as Japanese text often has.
    expect(unseenNumbers('２０％', said), isEmpty);
  });

  test('summary points are cited, timed and checked', () {
    final out = verifyAnalysis(_analysis(), _segs());
    final kp = out['key_points'] as List;
    expect(kp[0]['verified'], true);
    expect(kp[0]['time'], '0:02');
    expect(kp[0].containsKey('unseen'), false);
    expect(kp[1]['verified'], false);
    expect(kp[1]['unseen'], ['30']);
    // Cited one line off: moved to the line that really says it.
    final dec = (out['decisions'] as List).single;
    expect(dec['seg'], 3);
    expect(dec['time'], '0:08');
    final act = (out['action_items'] as List).single;
    expect(act['verified'], true);
    expect(act['time'], '0:12');
    expect(out['summary_unseen'], ['350']);
    expect(out['verification'], {'checked': 4, 'verified': 3, 'unseen': 2});
    expect(pointText(kp[0]), 'Doanh thu 1.500 triệu, tăng 20%');
  });

  test('reports saved before citations still load', () {
    final out = verifyAnalysis({
      'summary': 's',
      'key_points': ['Điểm 1', ''],
      'decisions': ['Quyết định 1'],
      'action_items': [
        {'task': 'Gửi báo giá', 'owner': 'B', 'due': ''},
        'not an object',
      ],
    }, _segs());
    expect(out['key_points'], ['Điểm 1']);
    expect(out['decisions'], ['Quyết định 1']);
    expect((out['action_items'] as List).single['task'], 'Gửi báo giá');
    expect(pointText('Điểm 1'), 'Điểm 1');
  });

  test('editing the transcript checks the report again', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.ogg',
      segments: _segs(),
      analysis: verifyAnalysis(_analysis(), _segs()),
    );
    expect(m.analysisStale, false);
    // The user fixes the line so the second key point is now really said.
    m.segments[1] = m.segments[1].withText(
      'Doanh thu quý này là 1.500 triệu, tăng 20%, lợi nhuận đạt 30%.',
    );
    transcriptChanged(m);
    expect(m.analysisStale, true);
    final kp = m.analysis!['key_points'] as List;
    expect(kp[1]['verified'], true);
    expect(kp[1].containsKey('unseen'), false);
    // Stale survives saving.
    expect(Meeting.fromJson(m.toJson()).analysisStale, true);
    expect(meetingMarkdown(m), contains('[0:02] Doanh thu 1.500 triệu'));
  });

  test('delete, merge and split keep doubts on the right line', () {
    Meeting meeting() => Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.ogg',
      segments: _segs(),
      doubts: [
        Doubt(line: 1, kind: 'unsure', text: 'triệu'),
        Doubt(line: 3, kind: 'sound', text: 'Lan', hint: 'Lân'),
      ],
    );

    final d = meeting();
    deleteLine(d, 0);
    expect(d.segments.length, 3);
    expect(d.doubts.map((x) => x.line), [0, 2]);
    expect(d.analysisStale, false); // nothing analysed yet

    final m = meeting();
    mergeWithNext(m, 1);
    expect(m.segments.length, 3);
    expect(m.segments[1].speaker, 'A');
    expect(m.segments[1].start, 2);
    expect(m.segments[1].end, 12);
    // Japanese is joined without a space.
    expect(m.segments[1].text, endsWith('20%.賛成です。来月から始めましょう。'));
    expect(m.doubts.map((x) => x.line), [1, 2]);

    final s = meeting();
    final text = s.segments[3].text;
    splitLine(s, 3, text.indexOf('trước'));
    expect(s.segments.length, 5);
    expect(s.segments[3].text, 'Lan gửi báo giá');
    expect(s.segments[4].text, 'trước ngày 15 nhé.');
    expect(s.segments[3].end, s.segments[4].start);
    expect(s.doubts.map((x) => x.line), [1, 3]);
  });

  test('joinText', () {
    expect(joinText('xin chào', 'mọi người'), 'xin chào mọi người');
    expect(joinText('賛成です。', '始めましょう'), '賛成です。始めましょう');
    expect(joinText('', 'a'), 'a');
  });
}
