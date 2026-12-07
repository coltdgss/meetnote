import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/stt.dart';

http.Response _json(Object body, {Map<String, String> headers = const {}}) =>
    http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );

/// A Gemini server that uploads the file and answers each transcription
/// request with the next entry of [answers].
MockClient _gemini(
  List<List<Map<String, Object>>> answers,
  List<String> asked,
) {
  var n = 0;
  return MockClient((req) async {
    if (req.url.path == '/upload/v1beta/files') {
      return _json({}, headers: {'x-goog-upload-url': 'https://up/1'});
    }
    if (req.url.host == 'up') {
      return _json({
        'file': {
          'name': 'files/1',
          'uri': 'https://files/1',
          'mimeType': 'audio/ogg',
          'state': 'ACTIVE',
        },
      });
    }
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    final parts = body['contents'][0]['parts'] as List;
    asked.add(parts.last['text'] as String);
    final text = jsonEncode({'segments': answers[n++]});
    return _json({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
          'finishReason': 'STOP',
        },
      ],
    });
  });
}

void main() {
  late File audio;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp();
    audio = File('${dir.path}/a.ogg')..writeAsBytesSync([1, 2, 3]);
  });

  test('short or unknown recordings go in one request', () {
    expect(geminiWindows(0), [(0.0, 0.0)]);
    expect(geminiWindows(2400), [(0.0, 2400.0)]);
  });

  test('long recordings are split into parts of about 30 minutes', () {
    expect(geminiWindows(5400), [
      (0.0, 1800.0),
      (1800.0, 3600.0),
      (3600.0, 5400.0),
    ]);
    // A short tail joins the part before it.
    expect(geminiWindows(3700), [(0.0, 1800.0), (1800.0, 3700.0)]);
  });

  test('a short meeting asks for the whole recording', () async {
    final asked = <String>[];
    httpClient = _gemini([
      [
        {'speaker': 'A', 'start': '00:01', 'end': '00:04', 'text': 'xin chào'},
        {'speaker': 'B', 'start': '00:05', 'end': '00:06', 'text': ' '},
      ],
    ], asked);
    final segs = await GeminiStt(
      'k',
      'm',
    ).transcribe(audio, language: 'vi', durationSec: 600);
    expect(segs.map((s) => s.text), ['xin chào']);
    expect(asked.single, isNot(contains('ONLY the part')));
  });

  test('parts of a long meeting are joined in order without doubles', () async {
    final asked = <String>[];
    httpClient = _gemini([
      [
        {
          'speaker': 'A',
          'start': '00:10',
          'end': '00:20',
          'text': 'Mở đầu cuộc họp',
        },
        {'speaker': 'B', 'start': '29:50', 'end': '30:05', 'text': 'Giá thầu'},
        // Past the end of the first part: the next part writes it.
        {'speaker': 'A', 'start': '30:10', 'end': '30:20', 'text': 'Tiếp'},
      ],
      [
        // Already written by the first part.
        {'speaker': 'B', 'start': '29:50', 'end': '30:05', 'text': 'Giá thầu'},
        {'speaker': 'A', 'start': '30:10', 'end': '30:20', 'text': 'Tiếp'},
        {
          'speaker': 'B',
          'start': '1:00:00',
          'end': '1:00:30',
          'text': 'Kết luận',
        },
      ],
    ], asked);
    final segs = await GeminiStt(
      'k',
      'm',
    ).transcribe(audio, language: 'vi', durationSec: 3700);
    expect(segs.map((s) => s.text), [
      'Mở đầu cuộc họp',
      'Giá thầu',
      'Tiếp',
      'Kết luận',
    ]);
    expect(segs.last.start, 3600);
    expect(asked, hasLength(2));
    expect(asked[0], contains('from 0:00 to 30:00'));
    expect(asked[1], contains('from 30:00 to 1:01:40'));
    // The second part is told who spoke before, to keep the labels.
    expect(asked[1], contains('A at 0:10: "Mở đầu cuộc họp"'));
  });

  test('a part that answers with its own times is moved into place', () async {
    final asked = <String>[];
    httpClient = _gemini([
      [
        {'speaker': 'A', 'start': '00:10', 'end': '00:20', 'text': 'Phần một'},
      ],
      [
        {'speaker': 'A', 'start': '00:05', 'end': '00:09', 'text': 'Phần hai'},
      ],
    ], asked);
    final segs = await GeminiStt(
      'k',
      'm',
    ).transcribe(audio, language: 'ja', durationSec: 3700);
    expect(segs.map((s) => s.text), ['Phần một', 'Phần hai']);
    expect(segs.last.start, 1805);
    expect(segs.last.end, 1809);
  });

  test('speaker samples keep one line per speaker', () {
    final s = speakerSamples([
      Segment(speaker: 'A', text: 'ngắn', start: 0, end: 1),
      Segment(speaker: 'A', text: 'Chào mọi người', start: 2, end: 3),
      Segment(speaker: 'A', text: 'Câu thứ hai dài', start: 4, end: 5),
      Segment(speaker: 'B', text: 'Tôi đồng ý nhé', start: 65, end: 66),
    ]);
    expect(s, 'A at 0:02: "Chào mọi người"\nB at 1:05: "Tôi đồng ý nhé"');
  });
}
