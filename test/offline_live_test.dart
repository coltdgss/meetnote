import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/projects.dart';
import 'package:meetnote/services/ai_translator.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/live_translate.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/transcript_edit.dart';
import 'package:meetnote/services/translator.dart';
import 'package:meetnote/services/wav_writer.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A network that can go away. What is open is lost with it.
class _Net {
  bool up = true;
  final open = <_Online>[];
  int opened = 0;

  void down() {
    up = false;
    for (final c in List.of(open)) {
      c.close();
    }
    open.clear();
  }
}

/// Writes one line for each second of sound it was sent.
mixin _Hears on LiveConnection {
  int frames = 0;
  int lineFrom = 0;
  String get by;
  final over = Completer<void>();

  void line() {
    if (frames == lineFrom) return;
    final a = lineFrom / 10, b = frames / 10;
    lineFrom = frames;
    onFinal?.call([
      Segment(speaker: 'A', text: '$by nói', start: a, end: b, lang: 'vi'),
    ]);
  }

  @override
  void send(Uint8List pcm) {
    frames++;
    if (frames - lineFrom == 10) line();
  }

  @override
  Future<void> end() async {
    line();
    close();
  }

  @override
  void close() {
    if (!over.isCompleted) over.complete();
  }

  @override
  Future<void> get done => over.future;
}

class _Online extends SonioxLive with _Hears {
  _Online(this.net) : super('k', language: 'vi+ja');
  final _Net net;
  @override
  String get by => 'mạng';
  @override
  Future<void> open() async {
    if (!net.up) throw const SocketException('offline');
    net.opened++;
    net.open.add(this);
  }
}

class _Device extends LiveConnection with _Hears {
  _Device({this.noPack = false});
  final bool noPack;
  @override
  String get by => 'máy';
  @override
  bool get canStall => false;
  @override
  bool get interimIsDraft => true;
  @override
  Future<void> open() async {
    if (noPack) throw StateError('no_local_pack');
  }
}

class _Engine extends TranslateEngine {
  final have = <String>{'vi', 'ja'};
  final asked = <String>[];
  @override
  bool get available => true;
  @override
  Future<Set<String>> models() async => have;
  @override
  Future<void> download(String lang) async {}
  @override
  Future<void> delete(String lang) async {}
  @override
  Future<Map<String, double>> identify(String text) async => {'vi': 1};
  @override
  Future<String> translate(String text, String from, String to) async {
    asked.add(text);
    return '翻訳';
  }

  @override
  Future<void> close() async {}
}

final _voice = Uint8List.view(
  Int16List.fromList([
    for (var i = 0; i < 1600; i++) i % 80 < 40 ? 6000 : -6000,
  ]).buffer,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Net net;
  late List<_Device> devices;
  late LiveTranscriber live;
  var noPack = false;
  var talk = 0;

  LiveTranscriber make({bool standIn = true}) => LiveTranscriber(
    'soniox',
    () => _Online(net),
    standIn: standIn
        ? () {
            devices.add(_Device(noPack: noPack));
            return devices.last;
          }
        : null,
  );

  setUp(() {
    net = _Net();
    devices = [];
    noPack = false;
    talk = 0;
    live = make();
  });
  tearDown(() => live.dispose());

  /// People talk for [sec] seconds: 5 at a time, then a second of quiet.
  /// [pause]: false, they never stop.
  Future<void> run(double sec, {bool pause = true}) async {
    for (var i = 0; i < (sec * 10).round(); i++, talk++) {
      live.add(pause && talk % 60 >= 50 ? Uint8List(3200) : _voice);
      live.debugRetryNow();
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// Everything said is in one line, and in one only.
  void whole(double sec) {
    final l = [...live.lines]..sort((a, b) => a.start.compareTo(b.start));
    var at = 0.0;
    for (final x in l) {
      expect(x.start, greaterThan(at - .11), reason: 'twice: ${x.start}');
      // Only quiet may be left out.
      for (var t = at + .15; t < x.start - .05; t += .1) {
        expect(t % 6, greaterThan(4.9), reason: 'missing: $t');
      }
      at = x.end;
    }
    expect(at, closeTo(sec, .11));
    expect([for (final g in live.gaps) '${g.start}-${g.end}'], isEmpty);
  }

  int of(String who) => live.lines.where((l) => l.text.startsWith(who)).length;

  test('lost for a moment: nothing changes hands, nothing is lost', () async {
    await run(8.5);
    net.down();
    await run(6);
    expect(live.onDevice, isFalse);
    net.up = true;
    await run(10);
    await live.finish();
    expect(devices, isEmpty);
    expect(live.deviceSpans, isEmpty);
    whole(24.5);
  });

  test('lost for long: the device goes on from where it stopped', () async {
    await run(8.5);
    net.down();
    await run(40);
    expect(live.onDevice, isTrue);
    expect(live.connected, isTrue);
    expect(live.failing, isTrue);
    expect(devices, hasLength(1));
    expect(live.deviceSpans.single.start, closeTo(8, .11));
    final before = of('mạng');
    net.up = true;
    await run(8);
    expect(live.onDevice, isTrue, reason: 'not steady yet');
    await run(12);
    expect(live.onDevice, isFalse);
    expect(live.failing, isFalse);
    await run(10);
    expect(of('mạng'), greaterThan(before));
    await live.finish();
    whole(78.5);
    // What the device heard is marked, and nothing else.
    expect(live.deviceSpans, hasLength(1));
    for (final l in live.lines) {
      expect(live.heardOnDevice(l), l.text.startsWith('máy'));
      expect(l.speaker, l.text.startsWith('máy') ? '?' : 'A');
    }
  });

  test('goes back in a pause, not in the middle of a sentence', () async {
    await run(2);
    net.down();
    await run(20, pause: false);
    net.up = true;
    await run(14, pause: false);
    expect(live.onDevice, isTrue);
    for (var i = 0; i < 6; i++) {
      live.add(Uint8List(3200));
      await Future<void>.delayed(Duration.zero);
    }
    expect(live.onDevice, isFalse);
  });

  test('nobody ever pauses: it goes back all the same', () async {
    await run(2);
    net.down();
    await run(20, pause: false);
    net.up = true;
    await run(32, pause: false);
    expect(live.onDevice, isFalse);
    await live.finish();
    whole(54);
  });

  test('coming and going: the device stays, words are heard once', () async {
    await run(5);
    net.down();
    await run(15);
    expect(live.onDevice, isTrue);
    for (var i = 0; i < 20; i++) {
      net.up = true;
      await run(4);
      net.down();
      await run(3);
    }
    expect(live.onDevice, isTrue);
    expect(devices, hasLength(1), reason: 'one device session all along');
    net.up = true;
    await run(20);
    expect(live.onDevice, isFalse);
    await live.finish();
    expect(live.deviceSpans, hasLength(1));
    whole(180);
  });

  test('short losses one after another are bridged', () async {
    for (var i = 0; i < 15; i++) {
      net.up = true;
      await run(6.3);
      net.down();
      await run(4);
    }
    net.up = true;
    await run(5);
    await live.finish();
    expect(devices, isEmpty);
    whole(159.5);
  });

  test('no pack: the part is transcribed after the meeting', () async {
    noPack = true;
    await run(5);
    net.down();
    await run(60);
    expect(live.onDevice, isFalse);
    expect(devices, hasLength(1), reason: 'not tried again and again');
    net.up = true;
    await run(10);
    await live.finish();
    expect(live.deviceSpans, isEmpty);
    expect(live.gaps, isNotEmpty);
  });

  test('turned off: as before', () async {
    live.dispose();
    live = make(standIn: false);
    await run(5);
    net.down();
    await run(60);
    expect(devices, isEmpty);
    await live.finish();
    expect(live.gaps, isNotEmpty);
  });

  test('ends while offline: the last words are there', () async {
    await run(5);
    net.down();
    await run(20.5);
    await live.finish();
    whole(25.5);
    expect(live.deviceSpans.single.end, closeTo(25.5, .11));
  });

  test('another language while offline: the device goes on in it', () async {
    await run(5);
    net.down();
    await run(20);
    live.renew();
    await run(5);
    expect(devices, hasLength(2));
    expect(live.onDevice, isTrue);
    await live.finish();
    whole(30);
    expect(live.deviceSpans, hasLength(1));
  });

  group('with settings', () {
    final s = Settings.instance;
    late Directory dir;
    final was = TranslateEngine.device;
    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'plan': 'paid',
        'uiLang': 'vi',
        'autoGlossary': false,
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (_) async => null,
          );
      dir = Directory.systemTemp.createTempSync('mn_off');
      MeetingStore.instance.useRoot(dir);
      ProjectStore.instance.dirOverride = dir;
      await ProjectStore.instance.load(force: true);
      await s.load();
      await s.setKey(ApiKey.soniox, 'k');
      await s.set('liveStt', 'soniox');
    });
    tearDown(() async {
      await s.setKey(ApiKey.soniox, '');
      await s.set('translateBy', 'device');
      await s.setBool('offlineLocal', true);
      TranslateEngine.device = was;
      TranslateEngine.instance = TranslateEngine.device;
      httpClient = http.Client();
      dir.deleteSync(recursive: true);
    });

    test('a meeting on the device never goes online', () async {
      expect(deviceStandsIn(s, 'soniox'), isTrue);
      expect(deviceStandsIn(s, 'local'), isFalse);
      await s.setBool('offlineLocal', false);
      expect(deviceStandsIn(s, 'soniox'), isFalse);
      final m = Meeting(
        id: 'm',
        title: '',
        createdAt: DateTime(2026),
        audioFile: 'a.wav',
        liveStt: 'local',
        deviceSpans: [MicGap(start: 0, end: 5, reason: 'on_device')],
      );
      expect(canHearOnline(s, m), isFalse);
      m.liveStt = 'soniox';
      expect(canHearOnline(s, m), isTrue);
      await s.setKey(ApiKey.soniox, '');
      expect(canHearOnline(s, m), isFalse);
    });

    test('offline lines are translated on the device', () async {
      final engine = TranslateEngine.device = _Engine();
      await s.set('translateBy', 'live');
      applyTranslateEngine();
      httpClient = MockClient((_) async => fail('nothing is to be sent'));
      net.up = false;
      await run(15);
      expect(live.onDevice, isTrue);
      final tr = LiveTranslator(
        live,
        spoken: () => ['vi', 'ja'],
        reader: () => 'vi',
        other: () => null,
        terms: () => const [],
      );
      addTearDown(tr.close);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(engine.asked, isNotEmpty);
      expect(live.lines.first.translation, '翻訳');
      expect(tr.usedDevice, isTrue);
    });

    test('without its packs they wait for the network', () async {
      TranslateEngine.device = _Engine()..have.clear();
      await s.set('translateBy', 'live');
      applyTranslateEngine();
      var sent = 0;
      httpClient = MockClient((_) async {
        sent++;
        return http.Response('{}', 500);
      });
      net.up = false;
      await run(15);
      final tr = LiveTranslator(
        live,
        spoken: () => ['vi', 'ja'],
        reader: () => 'vi',
        other: () => null,
        terms: () => const [],
      );
      addTearDown(tr.close);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent, 0);
      expect(live.lines.first.translation, isNull);
      expect(tr.failing, isFalse);
    });

    test('only the part asked for is sent again', () async {
      final m = Meeting(
        id: 'm',
        title: 'T',
        createdAt: DateTime(2026),
        audioFile: 'audio.wav',
        durationSec: 30,
        meetingLang: 'vi',
        liveStt: 'soniox',
        segments: [
          Segment(speaker: 'A', text: 'trước', start: 0, end: 9),
          Segment(speaker: 'B', text: 'trên máy', start: 10, end: 19),
          Segment(speaker: 'A', text: 'sau', start: 21, end: 29),
        ],
        doubts: [Doubt(line: 2, kind: 'unsure', text: 'sau')],
        deviceSpans: [MicGap(start: 10, end: 20, reason: 'on_device')],
      );
      await MeetingStore.instance.save(m);
      final path = await MeetingStore.instance.audioPath(m);
      final wav = WavWriter(path);
      await wav.open();
      for (var i = 0; i < 300; i++) {
        wav.add(_voice);
      }
      await wav.close();
      var uploaded = 0;
      httpClient = MockClient((r) async {
        final p = r.url.path;
        Object body = {'id': 't1', 'status': 'completed', 'file_id': 'f1'};
        if (r.method == 'POST' && p.endsWith('/files')) {
          uploaded += r.bodyBytes.length;
        } else if (p.endsWith('/transcript')) {
          body = {
            'tokens': [
              {'text': 'Chép', 'start_ms': 1000, 'end_ms': 4000},
              {'text': ' lại', 'start_ms': 4000, 'end_ms': 6000},
              // From the padding: said after the part.
              {
                'text': 'sau',
                'start_ms': 10600,
                'end_ms': 11000,
                'speaker': '2',
              },
            ],
          };
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      });
      final span = m.deviceSpans.single;
      final lines = await hearSpanOnline(m, span);
      // 11 of the 30 seconds.
      expect(uploaded, inInclusiveRange(32000 * 11, 32000 * 11 + 2000));
      replaceSpan(m, span, lines);
      expect(
        [for (final l in m.segments) l.text],
        ['trước', 'Chép lại', 'sau'],
      );
      expect(m.segments[1].speaker, 'B');
      expect(m.segments[1].start, closeTo(10.5, .01));
      expect(m.deviceSpans, isEmpty);
      expect(m.doubts.single.line, 2);
      expect(
        Directory(File(path).parent.path).listSync().map((f) => f.path),
        isNot(contains(contains('again_'))),
      );
    });

    test('the parts are kept with the meeting, and not paid for', () {
      final m = Meeting(
        id: 'm',
        title: '',
        createdAt: DateTime(2026),
        audioFile: 'a.wav',
        translatedOffline: true,
        deviceSpans: [MicGap(start: 10, end: 40, reason: 'on_device')],
      );
      final back = Meeting.fromJson(m.toJson());
      expect(back.deviceSpans.single.end, 40);
      expect(back.translatedOffline, isTrue);
      expect(onlineSec(m, 100), 70);
      expect(onlineSec(m, 20), 0);
    });
  });
}
