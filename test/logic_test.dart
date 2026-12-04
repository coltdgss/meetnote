import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/recorder.dart';
import 'package:meetnote/services/stt.dart';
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
    expect(p, contains('[1:05] Tanaka: おはよう'));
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
    expect(mimeForPath('/x/audio.ogg'), 'audio/ogg');
  });
}
