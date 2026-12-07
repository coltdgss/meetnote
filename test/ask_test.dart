import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/ask.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';

Meeting _m(String id, int day, Map<String, dynamic>? analysis) => Meeting(
  id: id,
  title: 'Họp $id',
  createdAt: DateTime(2026, 11, day),
  audioFile: 'a.m4a',
  analysis: analysis,
);

void main() {
  // Newest first, as on the home screen.
  final meetings = [
    _m('b', 20, {
      'summary': 'Chốt giá mới',
      'decisions': [
        {'text': 'Giá 120 triệu', 'seg': 3},
      ],
      'action_items': [
        {'task': 'Gửi hợp đồng', 'owner': 'Lan', 'due': '30/11/2026'},
      ],
    }),
    _m('x', 15, null),
    _m('a', 10, {
      'summary': 'Bàn giá',
      'decisions': [
        {'text': 'Giá 100 triệu'},
      ],
    }),
  ];

  test('reports go oldest first, numbered, without unanalysed meetings', () {
    final c = askContext(meetings);
    expect(c.used.map((m) => m.id), ['a', 'b']);
    expect(c.text, contains('[M1] Họp a — 2026-11-10'));
    expect(c.text, contains('[M2] Họp b — 2026-11-20'));
    expect(c.text, contains('- Gửi hợp đồng (owner: Lan) (due: 30/11/2026)'));
    expect(c.text.indexOf('[M1]'), lessThan(c.text.indexOf('[M2]')));
  });

  test('sources that name no real meeting are dropped', () {
    final used = askContext(meetings).used;
    final a = parseAsk({
      'answer': 'Giá chốt là 120 triệu.',
      'sources': [
        {'meeting': 2, 'point': 'Giá 120 triệu'},
        {'meeting': 9, 'point': 'bịa'},
        {'meeting': 'M1', 'point': 'Giá 100 triệu'},
      ],
      'open_items': [
        {'meeting': 2, 'task': 'Gửi hợp đồng', 'owner': 'Lan', 'due': '30/11'},
      ],
    }, used);
    expect(a.sources.map((r) => r.meeting.id), ['b', 'a']);
    expect(a.openItems.single.text, 'Gửi hợp đồng · Lan · 30/11');
  });

  test('a question is sent with the reports and answered', () async {
    late Map<String, dynamic> sent;
    httpClient = MockClient((req) async {
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': jsonEncode({
                'answer': 'Giá 120 triệu',
                'sources': [
                  {'meeting': 2, 'point': 'Giá 120 triệu'},
                ],
                'open_items': [],
              }),
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final a = await askMeetings(
      ClaudeAnalyzer('k', 'claude-opus-5-5'),
      'Giá chốt bao nhiêu?',
      meetings,
    );
    expect(a.answer, 'Giá 120 triệu');
    expect(a.sources.single.meeting.id, 'b');
    final content = sent['messages'][0]['content'] as List;
    expect(content.first['text'], contains('[M2] Họp b'));
    expect(content.last['text'], 'Question: Giá chốt bao nhiêu?');
    expect(sent['output_config']['format']['schema']['required'], [
      'answer',
      'sources',
      'open_items',
    ]);
  });
}
