import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/stt.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _done(String text) => {
  'status': 'completed',
  'audio_duration': 3,
  'utterances': [
    {'speaker': 'A', 'text': text, 'start': 0, 'end': 1500},
  ],
};

void main() {
  late File audio;
  setUp(() async {
    final dir = await Directory.systemTemp.createTemp();
    audio = File('${dir.path}/a.ogg')..writeAsBytesSync([1, 2, 3]);
  });

  test(
    'a new job is reported as soon as it is submitted, then cleared',
    () async {
      final paths = <String>[];
      var polls = 0;
      httpClient = MockClient((req) async {
        paths.add('${req.method} ${req.url.path}');
        if (req.url.path == '/v2/upload') {
          return _json({'upload_url': 'https://cdn/x'});
        }
        if (req.url.path == '/v2/transcript') return _json({'id': 'job1'});
        return _json(
          ++polls < 2 ? {'status': 'processing'} : _done('xin chào'),
        );
      });
      final jobs = <String?>[];
      final segs = await AssemblyAiStt(
        'k',
        pollEvery: Duration.zero,
      ).transcribe(audio, language: 'vi', onJob: jobs.add);
      expect(segs.single.text, 'xin chào');
      expect(jobs, ['job1', null]);
      expect(paths.where((p) => p == 'POST /v2/upload'), hasLength(1));
    },
  );

  test('a saved job is picked up without uploading again', () async {
    final paths = <String>[];
    httpClient = MockClient((req) async {
      paths.add('${req.method} ${req.url.path}');
      if (req.url.path == '/v2/transcript/job1') return _json(_done('tiếp'));
      return _json({'error': 'unexpected'}, 500);
    });
    final jobs = <String?>[];
    final segs = await AssemblyAiStt(
      'k',
      pollEvery: Duration.zero,
    ).transcribe(audio, language: 'vi', resumeJob: 'job1', onJob: jobs.add);
    expect(segs.single.text, 'tiếp');
    expect(paths, ['GET /v2/transcript/job1']);
    expect(jobs, [null]);
  });

  test('a saved job that is gone starts a new one', () async {
    final paths = <String>[];
    httpClient = MockClient((req) async {
      paths.add('${req.method} ${req.url.path}');
      switch (req.url.path) {
        case '/v2/transcript/old':
          return _json({'error': 'Transcript not found'}, 404);
        case '/v2/upload':
          return _json({'upload_url': 'https://cdn/x'});
        case '/v2/transcript':
          return _json({'id': 'new'});
        case '/v2/transcript/new':
          return _json(_done('mới'));
      }
      return _json({}, 500);
    });
    final jobs = <String?>[];
    final segs = await AssemblyAiStt(
      'k',
      pollEvery: Duration.zero,
    ).transcribe(audio, language: 'vi', resumeJob: 'old', onJob: jobs.add);
    expect(segs.single.text, 'mới');
    expect(paths, [
      'GET /v2/transcript/old',
      'POST /v2/upload',
      'POST /v2/transcript',
      'GET /v2/transcript/new',
    ]);
    expect(jobs, [null, 'new', null]);
  });

  test('a failed job is cleared and reported as an error', () async {
    httpClient = MockClient((req) async {
      if (req.url.path == '/v2/upload') {
        return _json({'upload_url': 'https://cdn/x'});
      }
      if (req.url.path == '/v2/transcript') return _json({'id': 'bad'});
      return _json({'status': 'error', 'error': 'Audio file is empty'});
    });
    final jobs = <String?>[];
    await expectLater(
      AssemblyAiStt(
        'k',
        pollEvery: Duration.zero,
      ).transcribe(audio, language: 'vi', onJob: jobs.add),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'Audio file is empty',
        ),
      ),
    );
    // A failed job is never waited for again.
    expect(jobs, ['bad', null]);
  });

  test('the running job is kept in meeting.json', () {
    final m = Meeting(
      id: '1',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
      sttJob: {'provider': 'assemblyai', 'id': 'job1'},
    );
    final back = Meeting.fromJson(
      jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>,
    );
    expect(back.sttJob, {'provider': 'assemblyai', 'id': 'job1'});
    m.sttJob = null;
    expect(m.toJson().containsKey('sttJob'), isFalse);
  });
}
