import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/condense.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/verify.dart';

Meeting _meeting(int lines) =>
    Meeting(
        id: 'm',
        title: 'Họp',
        createdAt: DateTime(2026, 12, 7),
        audioFile: 'a.ogg',
      )
      ..segments = [
        for (var i = 0; i < lines; i++)
          Segment(
            speaker: i.isEven ? 'A' : 'B',
            text: 'Câu số $i nói về ngân sách dự án',
            start: i * 5.0,
            end: i * 5.0 + 4,
          ),
      ];

/// Answers every Claude request with [answer] and keeps what was asked.
List<Map<String, dynamic>> _claude(Object Function(int n) answer) {
  final sent = <Map<String, dynamic>>[];
  httpClient = MockClient((req) async {
    sent.add(jsonDecode(req.body) as Map<String, dynamic>);
    return http.Response(
      jsonEncode({
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'text', 'text': jsonEncode(answer(sent.length))},
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
  return sent;
}

void main() {
  test('the big picture comes first in the one-request report', () {
    final keys = (analysisSchema['properties'] as Map).keys.toList();
    expect(keys.first, 'overview');
    expect(analysisSystemPrompt('vi'), contains('WHOLE PICTURE FIRST'));
  });

  test('second-pass parts are told the big picture', () async {
    final sent = _claude((_) => {'timeline': []});
    await ClaudeAnalyzer('k', 'm').analyze(
      system: 's',
      transcript: 'tr',
      part: reportParts.last,
      context: overviewContext({'goal': 'Chốt ngân sách'}),
    );
    final content = sent.single['messages'][0]['content'] as List;
    expect(content.last['text'], contains('BIG PICTURE'));
    expect(content.last['text'], contains('Chốt ngân sách'));
    expect(content.last['text'], contains('fill only these fields'));
  });

  test('conclusions are checked against the transcript like other points', () {
    final m = _meeting(3);
    final out = verifyAnalysis({
      'overview': {
        'goal': 'g',
        'conclusions': [
          {'text': 'c', 'seg': 2, 'quote': 'Câu số 1 nói về ngân sách'},
        ],
      },
    }, m.segments);
    final c = (out['overview'] as Map)['conclusions'] as List;
    expect((c.single as Map)['verified'], isTrue);
  });

  test('a short transcript is never condensed', () {
    expect(contextLimit(['gemini', 'claude']), contextChars('claude'));
    expect(transcriptParts(_meeting(10), 100000), [(0, 10)]);
  });

  test(
    'a long transcript becomes notes, each part read with the ones before',
    () async {
      final m = _meeting(40);
      final sent = _claude(
        (n) => {
          'summary': 'Phần $n',
          'points': [
            {'text': 'Điểm $n', 'seg': n * 10, 'quote': 'Câu số ${n * 10 - 1}'},
          ],
          'open_questions': n == 1 ? ['Ai duyệt?'] : [],
        },
      );
      final notes = await condenseTranscript(
        m,
        ClaudeAnalyzer('k', 'm'),
        limit: 1200,
        header: 'Glossary: X\n',
      );
      final parts = transcriptParts(m, 400);
      expect(sent, hasLength(parts.length));
      expect(parts.length, greaterThan(1));
      // The second part is read with the notes on the first.
      final second = (sent[1]['messages'][0]['content'] as List).first['text'];
      expect(second, contains('NOTES ON THE EARLIER PARTS'));
      expect(second, contains('Phần 1'));
      // Line numbers stay those of the whole transcript.
      expect(second, contains('[#${parts[1].$1 + 1} '));
      expect(notes, startsWith('Glossary: X'));
      expect(notes, contains('- [#10] Điểm 1'));
      expect(notes, contains('Open: Ai duyệt?'));
    },
  );

  test('the summary asks for customer intent and highlights', () {
    final p = analysisSystemPrompt('vi');
    expect(p, contains('customer_intent'));
    expect(p, contains('highlights'));
    expect(
      reportParts.expand((r) => r.keys),
      containsAll([
        'customer_intent',
        'highlights',
        'topics',
        'customer_questions',
        'risks',
      ]),
    );
  });

  test('longer meetings ask for a longer summary', () {
    expect(lengthGuide(10 * 60), contains('5 sentences'));
    expect(lengthGuide(10 * 60), contains('3 topics'));
    expect(lengthGuide(55 * 60), contains('11 sentences'));
    expect(lengthGuide(55 * 60), contains('7 topics'));
    expect(lengthGuide(4 * 60 * 60), contains('15 sentences'));
    expect(analysisSystemPrompt('vi', durationSec: 55 * 60), contains('55'));
  });

  test('the report can follow the meeting language', () {
    final p = analysisSystemPrompt('meeting');
    expect(p, contains('main language spoken in the meeting'));
  });

  test('topics get their times and questions keep their answers', () {
    final m = _meeting(20);
    final out = verifyAnalysis({
      'topics': [
        {
          'title': 'Ngân sách',
          'start_seg': 4,
          'end_seg': 9,
          'points': ['Chốt 200 triệu'],
        },
      ],
      'customer_questions': [
        {
          'question': 'Bao giờ triển khai?',
          'asked_by': 'B',
          'answer': 'Tháng 1',
          'answered': true,
          'seg': 5,
          'quote': 'Câu số 5 nói về ngân sách dự án',
        },
      ],
      'risks': [
        {'text': 'Lo ngân sách', 'seg': 3, 'quote': 'ngân sách dự án'},
      ],
    }, m.segments);
    final topic = (out['topics'] as List).first as Map;
    expect(topic['start'], isNotNull);
    final q = (out['customer_questions'] as List).first as Map;
    expect(q['answer'], 'Tháng 1');
    expect(q['verified'], isTrue);
    expect((out['risks'] as List).first['verified'], isTrue);
  });

  test('customer intent is shown with its level and evidence', () {
    final lines = intentLines({
      'primary': 'Mua 50 bản quyền',
      'secondary': '',
      'interest': 'high',
      'assessment': 'Khách đã hỏi lịch triển khai.',
    });
    expect(lines.first, contains('Mua 50 bản quyền'));
    expect(lines.length, 3);
    expect(lines[1], contains(t('interest_high')));
  });

  test(
    'the final pass reads all parts and rewrites only the summary',
    () async {
      final sent = _claude((_) => {'summary': 'Câu chuyện liền mạch'});
      final r = await ClaudeAnalyzer('k', 'm').analyze(
        system: 's',
        transcript: 'tr',
        part: synthesisPart,
        context: synthesisContext({
          'summary': 'cũ',
          'topics': [
            {'title': 'Ngân sách PLX'},
          ],
          'logic': {'score': 7},
        }),
      );
      expect(r['summary'], 'Câu chuyện liền mạch');
      final text = (sent.single['messages'][0]['content'] as List).last['text'];
      expect(text, contains('FINAL PASS'));
      expect(text, contains('Ngân sách PLX'));
      // The old summary and the bulky logic part are not sent again.
      expect(text, isNot(contains('"cũ"')));
      expect(text, isNot(contains('score')));
      expect(synthesisPart.keys, ['summary']);
    },
  );

  test('the big picture names people, a storyline and key facts', () {
    final o = (overviewSchema['properties'] as Map).keys;
    expect(o, containsAll(['participants', 'storyline', 'key_facts']));
    expect(overviewContext({}), contains('anchor'));
  });
}
