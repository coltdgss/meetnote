import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/learning.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/recorder.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/verify.dart';
import 'package:record/record.dart';

const sampleAnalysis = {
  'title': 'Họp kế hoạch Q1',
  'summary': 'Tóm tắt.',
  'key_points': ['Điểm 1'],
  'decisions': ['Quyết định 1'],
  'action_items': [
    {'task': 'Gửi báo giá', 'owner': 'B', 'due': 'thứ Sáu'},
  ],
  'logic': {
    'score': 7,
    'overall': 'Khá chặt chẽ.',
    'arguments': [
      {
        'time': '0:05',
        'speaker': 'A',
        'claim': 'Nên tăng ngân sách',
        'evidence': 'Doanh thu tăng 20%',
        'verdict': 'strong',
        'comment': '',
      },
    ],
    'contradictions': [],
    'fallacies': [],
    'gaps': ['Chưa có số liệu chi phí'],
    'open_questions': [],
  },
  'recommendations': ['Thu thập số liệu chi phí'],
  'timeline': [
    {'start': '0:00', 'end': '1:30', 'topic': 'Mở đầu', 'summary': '...'},
  ],
};

void main() {
  test('time helpers', () {
    expect(fmtTime(5), '0:05');
    expect(fmtTime(3725), '1:02:05');
    expect(parseTime('1:02:05'), 3725);
    expect(parseTime('02:30'), 150);
    expect(parseTime(12.5), 12.5);
    expect(parseTime('abc'), isNull);
  });

  test('meeting json round trip', () {
    final m = Meeting(
      id: '1',
      title: 'T',
      createdAt: DateTime.utc(2026, 12, 4),
      audioFile: 'audio.m4a',
      segments: [Segment(speaker: 'A', text: 'xin chào', start: 0, end: 1.5)],
      speakerNames: {'A': 'Lan'},
      analysis: Map<String, dynamic>.from(sampleAnalysis),
      status: MeetingStatus.done,
    );
    final back = Meeting.fromJson(jsonDecode(jsonEncode(m.toJson())));
    expect(back.segments.single.text, 'xin chào');
    expect(back.speakerName('A'), 'Lan');
    expect(back.status, MeetingStatus.done);
    expect(back.analysis!['logic']['score'], 7);
  });

  test('extractJsonObject handles fences and prose', () {
    expect(extractJsonObject('x', '```json\n{"a":1}\n```')['a'], 1);
    expect(extractJsonObject('x', 'Here: {"a":{"b":2}} done')['a']['b'], 2);
    expect(
      () => extractJsonObject('x', 'no json'),
      throwsA(isA<ApiException>()),
    );
  });

  test('analysis schema is strict on every object', () {
    void check(Map<String, dynamic> s) {
      if (s['type'] == 'object') {
        expect(s['additionalProperties'], false);
        expect(
          (s['required'] as List).toSet(),
          (s['properties'] as Map).keys.toSet(),
        );
        for (final v in (s['properties'] as Map).values) {
          check(Map<String, dynamic>.from(v as Map));
        }
      } else if (s['type'] == 'array') {
        check(Map<String, dynamic>.from(s['items'] as Map));
      }
    }

    check(analysisSchema);
    check(termsSchema);
  });

  test('transcript prompt uses speaker names and times', () {
    final m = Meeting(
      id: '1',
      title: 'T',
      createdAt: DateTime.utc(2026, 12, 4),
      audioFile: 'a.m4a',
      durationSec: 90,
      segments: [Segment(speaker: 'A', text: 'おはよう', start: 65, end: 70)],
      speakerNames: {'A': 'Tanaka'},
    );
    final p = transcriptForPrompt(m, glossary: 'PLX = sản phẩm');
    expect(p, contains('[#1 1:05] Tanaka: おはよう'));
    expect(p, contains('PLX = sản phẩm'));
  });

  test(
    'Claude analyzer sends structured output request and parses it',
    () async {
      late Map<String, dynamic> sent;
      late Map<String, String> headers;
      httpClient = MockClient((req) async {
        sent = jsonDecode(req.body);
        headers = req.headers;
        return http.Response(
          jsonEncode({
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'thinking', 'thinking': ''},
              {'type': 'text', 'text': jsonEncode(sampleAnalysis)},
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final res = await ClaudeAnalyzer(
        'k',
        'claude-opus-5-5',
      ).analyze(system: 'sys', transcript: 'tr');
      expect(res['title'], 'Họp kế hoạch Q1');
      expect(sent['output_config']['format']['type'], 'json_schema');
      expect(sent['fallbacks'], 'default');
      expect(headers['anthropic-beta'], 'server-side-fallback-2026-07-01');
      expect(headers['x-api-key'], 'k');
    },
  );

  test('analysis modes change prompt and Claude effort', () async {
    expect(analysisSystemPrompt('vi', mode: 'quick'), contains('QUICK'));
    expect(
      analysisSystemPrompt('ja', mode: 'expert', meetingType: 'sales'),
      allOf(contains('EXPERT'), contains('sales'), contains('Japanese')),
    );
    late Map<String, dynamic> sent;
    httpClient = MockClient((req) async {
      sent = jsonDecode(req.body);
      return http.Response(
        jsonEncode({
          'stop_reason': 'end_turn',
          'content': [
            {'type': 'text', 'text': jsonEncode(sampleAnalysis)},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await ClaudeAnalyzer(
      'k',
      'claude-opus-5-5',
    ).analyze(system: 's', transcript: 't', mode: 'expert');
    expect(sent['output_config']['effort'], 'high');
    expect(sent['max_tokens'], 32000);
    await ClaudeAnalyzer(
      'k',
      'claude-opus-5-5',
    ).analyze(system: 's', transcript: 't', mode: 'quick');
    expect(sent['output_config']['effort'], 'low');
  });

  test('Claude refusal becomes an error', () async {
    httpClient = MockClient(
      (_) async => http.Response(
        jsonEncode({'stop_reason': 'refusal', 'content': []}),
        200,
      ),
    );
    expect(
      ClaudeAnalyzer(
        'k',
        'claude-haiku-5-5',
      ).analyze(system: 's', transcript: 't'),
      throwsA(isA<ApiException>()),
    );
  });

  test('AssemblyAI upload, submit, poll', () async {
    final dir = await Directory.systemTemp.createTemp();
    final f = File('${dir.path}/a.m4a')..writeAsBytesSync([1, 2, 3]);
    Map<String, dynamic>? submitted;
    httpClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/v2/upload') {
        expect(req.bodyBytes, [1, 2, 3]);
        return http.Response(jsonEncode({'upload_url': 'https://cdn/x'}), 200);
      }
      if (path == '/v2/transcript') {
        submitted = jsonDecode(req.body);
        return http.Response(jsonEncode({'id': 't1', 'status': 'queued'}), 200);
      }
      return http.Response(
        jsonEncode({
          'status': 'completed',
          'utterances': [
            {
              'speaker': 'A',
              'text': 'Chào mọi người',
              'start': 250,
              'end': 2000,
            },
            {'speaker': 'B', 'text': 'よろしく', 'start': 2100, 'end': 3000},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final segs = await AssemblyAiStt('k').transcribe(f, language: 'auto');
    expect(submitted!['speaker_labels'], true);
    expect(submitted!['language_detection'], true);
    expect(segs.length, 2);
    expect(segs[0].start, 0.25);
    expect(segs[1].text, 'よろしく');
  });

  test('microphone modes map to recorder settings', () {
    final room = MeetingRecorder.configFor(
      extension: 'ogg',
      micMode: 'room',
      quality: 'standard',
      bluetooth: false,
    );
    expect(room.encoder, AudioEncoder.opus);
    expect(room.sampleRate, 16000);
    expect(room.noiseSuppress, false);
    expect(room.androidConfig.audioSource, AndroidAudioSource.voiceRecognition);
    expect(room.androidConfig.manageBluetooth, false);
    final near = MeetingRecorder.configFor(
      extension: 'm4a',
      micMode: 'near',
      quality: 'high',
      bluetooth: true,
    );
    expect(near.encoder, AudioEncoder.aacLc);
    expect(near.sampleRate, 48000);
    expect(near.noiseSuppress, true);
    expect(near.androidConfig.audioSource, AndroidAudioSource.mic);
    expect(near.androidConfig.manageBluetooth, true);
    // Far: the phone's normal microphone with automatic gain, no filters,
    // so voices 3-5 m away are loud enough to be recognised.
    final far = MeetingRecorder.configFor(
      extension: 'ogg',
      micMode: 'far',
      quality: 'standard',
      bluetooth: false,
    );
    expect(far.autoGain, true);
    expect(far.noiseSuppress, false);
    expect(far.echoCancel, false);
    expect(far.androidConfig.audioSource, AndroidAudioSource.mic);
    expect(room.autoGain, false);
    // Auto starts as room; the recording screen switches it when needed.
    final auto = MeetingRecorder.configFor(
      extension: 'ogg',
      micMode: 'auto',
      quality: 'standard',
      bluetooth: false,
    );
    expect(auto.androidConfig.audioSource, AndroidAudioSource.voiceRecognition);
    expect(auto.autoGain, false);
    expect(mimeForPath('/x/audio.ogg'), 'audio/ogg');
  });

  group('verification', () {
    final segs = [
      Segment(speaker: 'A', text: 'Chào mọi người.', start: 0, end: 2),
      Segment(
        speaker: 'A',
        text: 'Doanh thu tăng 20%, nên tăng ngân sách marketing.',
        start: 2,
        end: 8,
      ),
      Segment(speaker: 'B', text: '賛成です。来月から始めましょう。', start: 8, end: 12),
      Segment(speaker: 'B', text: 'Ai cũng thích sản phẩm', start: 12, end: 14),
      Segment(
        speaker: 'B',
        text: 'này, chắc chắn bán được.',
        start: 14,
        end: 18,
      ),
    ];

    test('finds exact quotes and fixes an off-by-one segment', () {
      expect(locateQuote(segs, 2, 'nên tăng ngân sách marketing'), (
        index: 1,
        verified: true,
      ));
      // Cited one line too late, different punctuation and case.
      expect(locateQuote(segs, 3, 'doanh thu tăng 20% nên tăng'), (
        index: 1,
        verified: true,
      ));
      // Japanese without spaces.
      expect(locateQuote(segs, 3, '来月から始めましょう'), (index: 2, verified: true));
      // A sentence split over two segments.
      expect(locateQuote(segs, 4, 'ai cũng thích sản phẩm này'), (
        index: 3,
        verified: true,
      ));
      // Wrong segment number, but the quote exists elsewhere.
      expect(locateQuote(segs, 99, 'Chào mọi người'), (
        index: 0,
        verified: true,
      ));
    });

    test('flags quotes that are not in the transcript', () {
      expect(locateQuote(segs, 2, 'chúng ta phải cắt giảm chi phí'), (
        index: 1,
        verified: false,
      ));
      expect(locateQuote(segs, 2, ''), (index: 1, verified: false));
      expect(locateQuote(segs, 0, 'không có'), (index: null, verified: false));
    });

    test('verifyAnalysis sets real times, flags and timeline', () {
      final out = verifyAnalysis({
        'title': 'x',
        'logic': {
          'arguments': [
            {'seg': 2, 'quote': 'nên tăng ngân sách', 'claim': 'c'},
            {'seg': 3, 'quote': 'giá sẽ giảm một nửa', 'claim': 'bịa'},
          ],
          'contradictions': [],
          'fallacies': [
            {'seg': 5, 'quote': 'Ai cũng thích sản phẩm'},
          ],
        },
        'timeline': [
          {'start_seg': 1, 'end_seg': 2, 'topic': 'Mở đầu'},
          {'start_seg': 3, 'end_seg': 99, 'topic': 'Ngân sách'},
        ],
      }, segs);
      final args = out['logic']['arguments'] as List;
      expect(args[0]['verified'], true);
      expect(args[0]['time'], '0:02');
      expect(args[1]['verified'], false);
      expect(args[1]['time'], '0:08');
      final fal = (out['logic']['fallacies'] as List).single;
      expect(fal['verified'], true);
      expect(fal['seg'], 4);
      expect(fal['time'], '0:12');
      expect(out['timeline'][0]['start'], '0:00');
      expect(out['timeline'][0]['end'], '0:08');
      expect(out['timeline'][1]['end'], '0:18');
      expect(out['verification'], {'checked': 3, 'verified': 2});
    });

    test('corrections only apply where the wrong text really is', () {
      final r = applyCorrections(segs, [
        {'seg': 2, 'wrong': 'marketing', 'right': 'Marketing PLX'},
        {'seg': 1, 'wrong': 'không có ở đây', 'right': 'x'},
        {'seg': 3, 'wrong': '来月', 'right': '来月'},
      ]);
      expect(r.applied, 1);
      expect(r.segments[1].text, contains('Marketing PLX'));
      expect(r.segments[1].original, segs[1].text);
      expect(r.segments[0].original, isNull);
      // Editing back to the recognised text clears the original.
      expect(r.segments[1].withText(segs[1].text).original, isNull);
      final json = Segment.fromJson(r.segments[1].toJson());
      expect(json.original, segs[1].text);
    });

    test('keyterms come from glossary and learned terms', () {
      final k = sttKeyterms(
        'PLX = sản phẩm mới\nCông ty Sakura; Tanaka、Lan\nmột mô tả rất dài có quá nhiều từ để làm thuật ngữ',
        ['plx', 'Hà Nội'],
      );
      expect(k, ['PLX', 'Công ty Sakura', 'Tanaka', 'Lan', 'Hà Nội']);
    });
  });

  test('AssemblyAI sends keyterms and retries without them', () async {
    final dir = await Directory.systemTemp.createTemp();
    final f = File('${dir.path}/a.ogg')..writeAsBytesSync([1]);
    final bodies = <Map<String, dynamic>>[];
    httpClient = MockClient((req) async {
      if (req.url.path == '/v2/upload') {
        return http.Response(jsonEncode({'upload_url': 'u'}), 200);
      }
      if (req.url.path == '/v2/transcript') {
        final b = jsonDecode(req.body) as Map<String, dynamic>;
        bodies.add(b);
        if (b.containsKey('keyterms_prompt')) {
          return http.Response(jsonEncode({'error': 'not supported'}), 400);
        }
        return http.Response(jsonEncode({'id': 't'}), 200);
      }
      return http.Response(
        jsonEncode({
          'status': 'completed',
          'utterances': [
            {'speaker': 'A', 'text': 'PLX', 'start': 0, 'end': 500},
          ],
        }),
        200,
      );
    });
    final segs = await AssemblyAiStt('k')
        .transcribe(f, language: 'vi', keyterms: ['PLX', 'Tanaka']);
    expect(bodies.first['keyterms_prompt'], ['PLX', 'Tanaka']);
    expect(bodies.last.containsKey('keyterms_prompt'), false);
    expect(segs.single.text, 'PLX');
  });

  test('term pass uses its own schema', () async {
    late Map<String, dynamic> sent;
    httpClient = MockClient((req) async {
      sent = jsonDecode(req.body);
      return http.Response(
        jsonEncode({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': jsonEncode({
                'terms': ['PLX'],
                'corrections': [],
              }),
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final r = await ClaudeAnalyzer('k', 'claude-opus-5-5').extractTerms('tr');
    expect(r['terms'], ['PLX']);
    expect(sent['output_config']['format']['schema'], termsSchema);
    expect(sent['output_config']['effort'], 'low');
  });

  group('self-learning', () {
    test('diffFix finds the changed words', () {
      expect(
        diffFix(
          'Gửi báo giá cho công ty xa cu ra nhé',
          'Gửi báo giá cho công ty Sakura nhé',
        ),
        (wrong: 'xa cu ra', right: 'Sakura'),
      );
      // Partial word edit widens to the whole word.
      expect(diffFix('dự án Plx mới', 'dự án PLX mới'), (
        wrong: 'Plx',
        right: 'PLX',
      ));
      // Japanese: no widening across the sentence.
      expect(diffFix('田中さんの会社は佐倉です', '田中さんの会社はサクラです'), (
        wrong: '佐倉',
        right: 'サクラ',
      ));
      // Nothing to learn from pure insertions, deletions or rewrites.
      expect(diffFix('xin chào', 'xin chào'), isNull);
      expect(diffFix('Doanh thu tăng 20%', 'Doanh thu tăng 25%'), isNull);
      expect(diffFix('à thì xin chào', 'xin chào'), isNull);
      expect(
        diffFix(
          'một câu hoàn toàn khác với câu kia rất nhiều chữ ở đây',
          'chẳng liên quan gì đến câu ban đầu cả nhé mọi người ơi',
        ),
        isNull,
      );
    });

    test('learned fixes apply to whole words only and keep the original', () {
      final segs = [
        Segment(
          speaker: 'A',
          text: 'Công ty xa cu ra gửi Plx.',
          start: 0,
          end: 1,
        ),
        Segment(speaker: 'B', text: 'Explx không đổi', start: 1, end: 2),
        Segment(speaker: 'B', text: '佐倉の件です', start: 2, end: 3),
      ];
      final r = applyLearnedFixes(segs, {
        'xa cu ra': 'Sakura',
        'Plx': 'PLX',
        '佐倉': 'サクラ',
      });
      expect(r.segments[0].text, 'Công ty Sakura gửi PLX.');
      expect(r.segments[0].original, segs[0].text);
      expect(r.segments[1].text, 'Explx không đổi');
      expect(r.segments[1].original, isNull);
      expect(r.segments[2].text, 'サクラの件です');
      expect(r.applied, 3);
    });

    test('fix lines round trip and lessons prompt', () {
      final f = parseFixLines('xa cu ra → Sakura\nPlx -> PLX\nrác\n => x');
      expect(f, {'xa cu ra': 'Sakura', 'Plx': 'PLX'});
      expect(parseFixLines(fixLines(f)), f);
      expect(lessonsPrompt([]), '');
      expect(
        lessonsPrompt(['Tóm tắt ngắn hơn']),
        contains('- Tóm tắt ngắn hơn'),
      );
    });

    test('meeting keeps speaker guesses', () {
      final m = Meeting(
        id: '1',
        title: 'T',
        createdAt: DateTime.utc(2026),
        audioFile: 'a.ogg',
        speakerGuesses: {'A': 'Lan'},
      );
      expect(
        Meeting.fromJson(jsonDecode(jsonEncode(m.toJson()))).speakerGuesses,
        {'A': 'Lan'},
      );
    });
  });
}
