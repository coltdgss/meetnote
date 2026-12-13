import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/brief.dart';
import 'package:meetnote/services/email.dart';

Meeting _meeting(Map<String, dynamic>? analysis) => Meeting(
  id: 'a',
  title: '# Kế hoạch ra mắt',
  createdAt: DateTime(2026, 12, 9, 10),
  audioFile: 'a.m4a',
  durationSec: 600,
  analysis: analysis,
);

void main() {
  test('opening, key points as a list, then conclusion', () {
    final b = meetingBrief(
      _meeting({
        'overview': {
          'goal': 'Chốt kế hoạch thử nghiệm tại Nhật',
          'outcome': 'Chốt thử nghiệm ở Osaka từ 10/1',
        },
        'summary': 'Nhóm thống nhất chạy thử.',
        'key_points': [
          {'text': 'Thử 50 khách hàng ở Osaka', 'seg': 4},
          {'text': 'thử 50 khách hàng  ở Osaka', 'seg': 5},
          {'text': 'Cần số liệu khảo sát', 'seg': 10},
        ],
        'decisions': [
          {'text': 'Bắt đầu 10/1', 'status': 'final'},
          {'text': 'Bắt đầu 1/12', 'status': 'changed'},
        ],
        'action_items': [
          {'task': 'Chọn 2 người hỗ trợ', 'owner': 'Tanaka', 'due': 'tuần sau'},
        ],
      }),
    );
    expect(b, startsWith('Kế hoạch ra mắt\n'));
    final open = b.indexOf('Chốt kế hoạch thử nghiệm');
    final body = b.indexOf('- Thử 50 khách hàng ở Osaka');
    final end = b.indexOf('Chốt thử nghiệm ở Osaka');
    expect(open, greaterThan(0));
    expect(body, greaterThan(open));
    expect(end, greaterThan(body));
    expect(RegExp('50 khách hàng').allMatches(b).length, 1);
    expect(b, contains('- Bắt đầu 10/1'));
    expect(b, isNot(contains('1/12')));
    expect(b, contains('- Chọn 2 người hỗ trợ · Tanaka · tuần sau'));
    expect(b, isNot(contains('Nhóm thống nhất')));
  });

  test('falls back to summary, key facts and conclusions', () {
    final b = meetingBrief(
      _meeting({
        'summary': 'Họp nhanh về ngân sách.',
        'overview': {
          'key_facts': ['Ngân sách 1.200 triệu'],
          'conclusions': [
            {'text': 'Giữ ngân sách'},
          ],
        },
      }),
    );
    expect(b, contains('Họp nhanh về ngân sách.'));
    expect(b, contains('- Ngân sách 1.200 triệu'));
    expect(b, contains('- Giữ ngân sách'));
  });

  test('meeting order, unverified points left out, open questions', () {
    final b = meetingBrief(
      _meeting({
        'key_points': [
          {'text': 'Ý sau', 'seg': 9, 'verified': true},
          {'text': 'Ý bịa', 'seg': 5, 'verified': false},
          {'text': 'Ý trước', 'seg': 2, 'verified': true},
        ],
        'customer_questions': [
          {'question': 'Tiêu chí mở rộng?', 'answered': false},
          {'question': 'Ai hỗ trợ?', 'answered': true, 'answer': 'Tanaka'},
        ],
      }),
    );
    expect(b.indexOf('Ý trước'), lessThan(b.indexOf('Ý sau')));
    expect(b, isNot(contains('Ý bịa')));
    expect(b, contains('- Tiêu chí mở rộng?'));
    expect(b, isNot(contains('Ai hỗ trợ?')));
  });

  test('the body lists at most $briefMaxPoints points', () {
    final b = meetingBrief(
      _meeting({
        'key_points': [for (var i = 0; i < 12; i++) 'Ý $i'],
      }),
    );
    expect(
      RegExp(r'^- Ý', multiLine: true).allMatches(b).length,
      briefMaxPoints,
    );
  });

  test('no analysis, no brief; the email still has the title', () {
    final m = _meeting(null);
    expect(meetingBrief(m), '');
    expect(emailBody(m), startsWith('Kế hoạch ra mắt\n'));
  });
}
