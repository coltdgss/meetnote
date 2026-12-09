import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/email.dart';

void main() {
  final m = Meeting(
    id: 'a',
    title: '# Họp giao ban',
    createdAt: DateTime(2026, 12, 9, 10),
    audioFile: 'a.m4a',
    durationSec: 1800,
    analysis: {
      'overview': {'goal': 'Chốt ngân sách', 'outcome': 'Đã chốt'},
      'summary': 'Cả nhóm thống nhất.',
      'decisions': [
        {'text': 'Giữ 500 triệu', 'status': 'final'},
        {'text': 'Cắt 100 triệu', 'status': 'changed'},
      ],
      'action_items': [
        {'task': 'Gửi báo giá', 'owner': 'Lan', 'due': 'thứ Sáu'},
      ],
    },
  );

  test('the email body has the outcome, decisions and tasks', () {
    final b = emailBody(m, attached: true);
    expect(b, startsWith('Họp giao ban\n'));
    expect(b, contains('Giữ 500 triệu'));
    expect(b, isNot(contains('Cắt 100 triệu')));
    expect(b, contains('Gửi báo giá'));
    expect(b, contains('Lan'));
  });

  test('recipients are split on commas, semicolons and spaces', () {
    expect(parseRecipients('a@x.vn, b@y.jp;c@z.com  nope'), [
      'a@x.vn',
      'b@y.jp',
      'c@z.com',
    ]);
  });

  test('mailto links are encoded and long bodies cut', () {
    final u = mailtoUri(
      ['a@x.vn', 'b@y.jp'],
      subject: 'Họp & chốt',
      body: 'x' * 3000,
    );
    expect(u.scheme, 'mailto');
    expect(u.toString(), contains('a%40x.vn,b%40y.jp'));
    expect(u.toString(), contains('H%E1%BB%8Dp%20%26%20ch%E1%BB%91t'));
    expect(u.toString().length, lessThan(2000));
  });
}
