import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/usage.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> load() async {
  SharedPreferences.setMockInitialValues({
    'liveStt': 'off',
    'sttProvider': 'assemblyai',
    'plan': 'paid',
    'autoGlossary': false,
    'voiceMatch': false,
    'calendarLink': false,
    'liveLocalDefault': true,
  });
  final ms = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  ms.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (c) async =>
        c.method == 'read' &&
            (c.arguments as Map)['key'].toString().contains('assembly')
        ? 'k'
        : null,
  );
  await Settings.instance.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final store = MeetingStore.instance;
  final calls = <String>[];
  Meeting mk(String id, {Map<String, String>? job}) => Meeting(
    id: id,
    title: 'T',
    createdAt: DateTime.now(),
    audioFile: 'audio.ogg',
    durationSec: 60,
    status: MeetingStatus.done,
    meetingLang: 'vi',
    sttJob: job,
    segments: [Segment(speaker: 'A', text: 'ban cu', start: 0, end: 2)],
  );
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pipe');
    store.useRoot(dir);
    calls.clear();
    await load();
    httpClient = MockClient((r) async {
      calls.add('${r.method} ${r.url.path}');
      if (r.url.path.endsWith('/upload')) {
        return http.Response(jsonEncode({'upload_url': 'u'}), 200);
      }
      if (r.method == 'POST') {
        return http.Response(jsonEncode({'id': 'new'}), 200);
      }
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'id': 'j',
            'status': 'completed',
            'text': 'x',
            'utterances': [
              {
                'speaker': 'A',
                'text': 'tu job ${r.url.pathSegments.last}',
                'start': 0,
                'end': 2000,
                'words': [],
              },
            ],
          }),
        ),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
  });
  Future<void> put(Meeting m) async {
    await store.save(m);
    await File('${dir.path}/${m.id}/audio.ogg').writeAsBytes(Uint8List(2000));
  }

  test('two quick starts run once', () async {
    await put(mk('a'));
    final a = Pipeline.instance.process('a'),
        b = Pipeline.instance.process('a');
    await Future.wait([a, b]);
    expect(
      calls.where((x) => x.endsWith('/upload')).length,
      1,
      reason: '$calls ${(await store.load('a'))!.error}',
    );
  });
  test('language changed: the old-language job is not reused', () async {
    final m = mk('b', job: {'provider': 'assemblyai', 'id': 'old-vi'});
    m.sttJob = {...m.sttJob!, 'lang': 'vi'};
    m.setMeetingLang('ja');
    await put(m);
    await Pipeline.instance.process('b');
    expect(
      (await store.load('b'))!.segments.single.text,
      isNot(contains('old-vi')),
      reason: '$calls',
    );
  });
  test('after a failed re-transcription, retry transcribes again', () async {
    httpClient = MockClient((r) async => http.Response('{"error":"bad"}', 400));
    await put(mk('c'));
    await Pipeline.instance.process('c');
    final m = (await store.load('c'))!;
    expect(m.status, MeetingStatus.error);
    // What home, meeting banner and online retry all pass:
    expect(m.segments, isNotEmpty);
    expect(m.needsTranscript, isTrue);
  });
  test('a job in the same language is picked up again', () async {
    await put(
      mk('d', job: {'provider': 'assemblyai', 'id': 'old', 'lang': 'vi'}),
    );
    await Pipeline.instance.process('d');
    final m = (await store.load('d'))!;
    expect(m.segments.single.text, contains('old'));
    expect(m.needsTranscript, isFalse);
  });
  tearDown(() {
    Usage.instance.reset();
    dir.deleteSync(recursive: true);
  });
}
