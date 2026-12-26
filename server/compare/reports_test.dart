/// Writes each sample meeting's report twice through the app's own code, with
/// `report_mix` off and on. Started by run.sh, never by the normal tests.
library;

// It runs as a test, only outside the test folder.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:meetnote/edition.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/account.dart';
import 'package:meetnote/services/exec_report.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/http_util.dart';
import 'package:meetnote/services/pipeline.dart';
import 'package:meetnote/services/llm.dart';
import 'package:meetnote/services/prompts.dart';
import 'package:meetnote/services/rolling.dart';
import 'package:meetnote/services/second_language.dart';
import 'package:meetnote/services/verify.dart';
import 'package:meetnote/settings.dart';
import 'package:meetnote/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _env = Platform.environment;

/// Lines "A: text" as segments, at the pace people speak in meetings:
/// 130 words a minute, or 300 characters where words are not spaced.
List<Segment> readMeeting(File f) {
  var at = 0.0;
  return [
    for (final l in f.readAsLinesSync())
      if (RegExp(r'^([A-Z]): (.+)$').firstMatch(l) case final x?)
        () {
          final text = x[2]!;
          final spaced = RegExp(r'[぀-ヿ一-鿿]').allMatches(text).length < 3;
          final len = spaced
              ? text.split(' ').length / 130 * 60
              : text.length / 300 * 60;
          final s = Segment(
            speaker: x[1]!,
            text: text,
            start: at,
            end: at + len,
          );
          at += len;
          return s;
        }(),
  ];
}

Future<Map<String, dynamic>> _hub(
  String method,
  String path, [
  Object? body,
]) async {
  final r = http.Request(method, Uri.parse('$accountServer/v1/hub/$path'))
    ..headers['authorization'] = 'Bearer compare';
  if (body != null) r.body = jsonEncode(body);
  final res = await http.Response.fromStream(await httpClient.send(r));
  if (res.statusCode != 200) throw 'hub $path: ${res.statusCode} ${res.body}';
  return jsonDecode(res.body) as Map<String, dynamic>;
}

/// The counters of `ai_part`, over all days.
Future<Map<String, num>> _parts() async {
  final sum = <String, num>{};
  for (final d in ((await _hub('GET', 'metrics'))['days'] as Map).values) {
    for (final e in (d as Map).entries) {
      final k = '${e.key}';
      if (k.startsWith('ai_part.')) {
        sum[k.substring(8)] = (sum[k.substring(8)] ?? 0) + (e.value as num);
      }
    }
  }
  return sum;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reports with and without the mix', timeout: Timeout.none, () async {
    if (!isPlayEdition || !accountServer.startsWith('http://127.0.0.1')) {
      fail('Start this with run.sh.');
    }
    // The test framework answers every request with 400 otherwise.
    HttpOverrides.global = null;
    httpClient = http.Client();
    final dir = Directory.systemTemp.createTempSync('compare');
    addTearDown(() => dir.deleteSync(recursive: true));
    final secrets = <String, String?>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (c) async {
              final a = c.arguments as Map;
              if (c.method == 'write') secrets['${a['key']}'] = '${a['value']}';
              return c.method == 'read' ? secrets['${a['key']}'] : null;
            },
          );
    for (final name in const [
      'plugins.flutter.io/path_provider',
      'com.ryanheise.just_audio.methods',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (c) async =>
            name.endsWith('path_provider') ? dir.path : <String, Object?>{},
      );
    }
    MeetingStore.instance.useRoot(dir);
    final lang = _env['REPORT_LANG'] ?? 'en';
    // What is compared: report_mix, or report_translate with REPORT_LANG=both.
    final flag = _env['SWITCH'] ?? 'report_mix';
    SharedPreferences.setMockInitialValues({
      'uiLang': lang == 'both' ? 'vi' : lang,
    });
    await Settings.instance.load();
    await Account.instance.load();

    final out = Directory(_env['OUT']!)..createSync(recursive: true);
    final only = (_env['ONLY'] ?? '').split(' ').where((x) => x.isNotEmpty);
    final files = [
      for (final f in Directory(_env['MEETINGS']!).listSync().whereType<File>())
        if (f.path.endsWith('.txt')) f,
    ]..sort((a, b) => a.path.compareTo(b.path));
    var n = 0;
    for (final f in files) {
      final name = f.uri.pathSegments.last.replaceAll('.txt', '');
      if (only.isNotEmpty && !only.contains(name)) continue;
      // The order changes, so neither way always finds the server busier.
      for (final mix in n.isEven ? [false, true] : [true, false]) {
        await _hub('PATCH', 'settings', {flag: mix});
        await Account.instance.refresh();
        final state = Account.instance.state!;
        expect(
          flag == 'report_mix' ? state.reportMix : state.reportTranslate,
          mix,
        );
        final before = await _parts();
        final segments = readMeeting(f);
        final m = Meeting(
          id: '$name-${mix ? 'mix' : 'one'}',
          title: '#',
          // Another second for each run: the second one must not find the
          // transcript in the cache of the first.
          createdAt: DateTime(2027, 1, 12, 10, 0, ++n),
          audioFile: 'audio.ogg',
          durationSec: segments.last.end.round(),
          status: MeetingStatus.recorded,
          outputLang: lang,
          segments: segments,
        );
        // Notes as made while recording: a stretch every ten minutes.
        final notes = Analyzer.fromSettings(
          Settings.instance,
          fast: true,
          meeting: m,
          part: 'notes',
        );
        var from = 0;
        for (var i = 1; i < segments.length; i++) {
          if (segments[i].end - segments[from].start < 600) continue;
          final part = segments.sublist(from, i);
          final answer = await notes.chunkNotes(
            chunkSystemPrompt(writeLangFor(m, Settings.instance)),
            chunkPrompt(part, m.liveChunks, ''),
          );
          m.liveChunks.add(chunkFromAnswer(answer, part));
          from = i;
        }
        await MeetingStore.instance.save(m);

        final clock = Stopwatch()..start();
        Meeting? live;
        int? firstMs;
        void look() {
          if (live == null) {
            // From the first call on this is the object being worked on.
            MeetingStore.instance.load(m.id).then((x) => live ??= x);
          } else if (firstMs == null && execOf(live!) != null) {
            firstMs = clock.elapsedMilliseconds;
          }
        }

        Pipeline.instance.addListener(look);
        await Pipeline.instance.process(m.id, transcribe: false);
        Pipeline.instance.removeListener(look);
        final r = (await MeetingStore.instance.load(m.id))!;
        expect(r.error, isNull, reason: m.id);
        expect(execOf(r), isNotNull, reason: '${m.id}: no director report');

        // The last counters are written after the answer has been sent.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final after = await _parts();
        final parts = {
          for (final e in after.entries)
            if (e.value != (before[e.key] ?? 0))
              e.key: e.value - (before[e.key] ?? 0),
        };
        num total(String end) => parts.entries
            .where((e) => e.key.endsWith(end))
            .fold<num>(0, (a, e) => a + e.value);
        final faults = partFaults({...r.analysis!}..remove('exec'), r.segments);
        final result = {
          'meeting': name,
          'mix': mix,
          'minutes': segments.last.end / 60,
          'cost_usd': total('.cost_micros') / 1e6,
          'first_seconds': (firstMs ?? clock.elapsedMilliseconds) / 1000,
          'all_seconds': clock.elapsedMilliseconds / 1000,
          'rewritten': [
            for (final k in parts.keys)
              if (k.contains('_redo.') && k.endsWith('.n'))
                k.split('_redo').first,
          ],
          'wrong_quotes': faults.quotes,
          'unseen_numbers': faults.numbers.toList(),
          'unseen_in_exec': execOf(r)!['unseen'] ?? const [],
          'parts': parts,
          'director': execMarkdown(r),
          'report': meetingMarkdown(r),
        };
        File(
          '${out.path}/${m.id}.json',
        ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(result));
        // ignore: avoid_print
        print(
          '${m.id}: ${(result['cost_usd'] as double).toStringAsFixed(3)} USD, '
          'director after ${result['first_seconds']} s, '
          'all after ${result['all_seconds']} s',
        );
      }
    }
    expect(n, isPositive, reason: 'no meetings found');
  });
}
