// Runs inside the real app on an Android emulator (see
// .github/workflows/lite-emulator.yml and tool/emulator_check.sh). It talks
// to a helper on the CI machine (tool/emulator_helper.py) for the sample
// speech, to send back screenshots and results, and to grant permissions.
//
// What it checks:
//  1. Packs download and install the way a user's phone does it.
//  2. Recording through the record screen, with the in-meeting language
//     button (Vietnamese -> Japanese -> Vietnamese).
//  3. A Vietnamese–Japanese–Vietnamese meeting transcribed with the
//     language switches, and the user's own words (all meetings and per
//     project).
//  4. The "send report by email" button, with and without a mail app.
//  5. A simulated meeting room: far voices, room echo and noise, through
//     "Near" and "Meeting room" with and without noise cleaning, and from
//     the original sound. This is a simulation, not a real microphone.
//  6. Screens in right-to-left and tall scripts.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meetnote_lite/ads/ads.dart';
import 'package:meetnote_lite/ads/remove_ads.dart';
import 'package:meetnote_lite/live_text.dart';
import 'package:meetnote_lite/playback.dart';
import 'package:meetnote_lite/search.dart';
import 'package:meetnote_lite/screens/search_screen.dart';
import 'package:meetnote_lite/script_filter.dart';
import 'package:meetnote_lite/audio_setup.dart';
import 'package:meetnote_lite/i18n.dart';
import 'package:meetnote_lite/legal.dart';
import 'package:meetnote_lite/main.dart';
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/packs.dart';
import 'package:meetnote_lite/recorder.dart';
import 'package:meetnote_lite/screens/meeting.dart';
import 'package:meetnote_lite/screens/record.dart';
import 'package:meetnote_lite/screens/settings_screen.dart';
import 'package:meetnote_lite/screens/stats_screen.dart';
import 'package:meetnote_lite/settings.dart';
import 'package:meetnote_lite/stats.dart';
import 'package:meetnote_lite/store.dart';
import 'package:meetnote_lite/transcriber.dart';
import 'package:meetnote_lite/wav.dart';
import 'package:meetnote_lite/words.dart';

const helper = String.fromEnvironment('HELPER', defaultValue: 'http://10.0.2.2:8765');

/// Android 7 runs the shorter list (no email check, no room simulation).
const full = bool.fromEnvironment('FULL', defaultValue: true);

// ---- talking to the helper ----

final _http = HttpClient();

Future<List<int>> _get(String path) async {
  final req = await _http.getUrl(Uri.parse('$helper$path'));
  final res = await req.close();
  final out = <int>[];
  await for (final c in res) {
    out.addAll(c);
  }
  if (res.statusCode != 200) throw StateError('$path: ${res.statusCode}');
  return out;
}

Future<String> _getText(String path) async => utf8.decode(await _get(path));

Future<void> _post(String path, List<int> body) async {
  final req = await _http.postUrl(Uri.parse('$helper$path'));
  req.contentLength = body.length;
  req.add(body);
  await (await req.close()).drain<void>();
}

Future<void> report(String what, Map<String, Object?> data) async {
  final line = jsonEncode({'what': what, ...data});
  // ignore: avoid_print
  print('RESULT $line');
  try {
    await _post('/result', utf8.encode(line));
  } catch (_) {}
}

// ---- screens ----

/// Taps [f] in the screen's list, scrolling down to it first: lists build
/// only what is on screen.
Future<void> tapInList(WidgetTester tester, Finder f) async {
  final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(f, 300, scrollable: list);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(f.last);
}

Future<void> settle(WidgetTester tester, [double seconds = 1.5]) async {
  final steps = (seconds * 5).ceil();
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> shot(WidgetTester tester, String name) async {
  await settle(tester, 1);
  final rv = tester.binding.renderViews.first;
  final layer = rv.debugLayer! as OffsetLayer;
  final dpr = tester.view.devicePixelRatio;
  final img = await layer.toImage(Offset.zero & (rv.size * dpr), pixelRatio: 1.5 / dpr);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  await _post('/shot/$name', data!.buffer.asUint8List());
}

NavigatorState nav(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

Future<void> openScreen(WidgetTester tester, Widget screen) async {
  nav(tester).push(MaterialPageRoute<void>(builder: (_) => screen));
  await settle(tester, 2);
}

Future<void> backHome(WidgetTester tester) async {
  nav(tester).popUntil((r) => r.isFirst);
  await settle(tester, 1);
}

// ---- scoring ----

String norm(String s, {bool keepSpaces = true}) {
  var x = s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
  x = x.replaceAll(RegExp(r'\s+'), ' ').trim();
  return keepSpaces ? x : x.replaceAll(' ', '');
}

int editDistance<T>(List<T> a, List<T> b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      cur[j] = math.min(
        math.min(cur[j - 1] + 1, prev[j] + 1),
        prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    prev = cur;
  }
  return prev[b.length];
}

/// Word error rate (Vietnamese) in percent.
double wer(String ref, String hyp) {
  final r = norm(ref).split(' ').where((w) => w.isNotEmpty).toList();
  final h = norm(hyp).split(' ').where((w) => w.isNotEmpty).toList();
  if (r.isEmpty) return h.isEmpty ? 0 : 100;
  return 100 * editDistance(r, h) / r.length;
}

/// Character error rate (Japanese, also given for Vietnamese) in percent.
double cer(String ref, String hyp) {
  final r = norm(ref, keepSpaces: false).split('');
  final h = norm(hyp, keepSpaces: false).split('');
  if (r.isEmpty) return h.isEmpty ? 0 : 100;
  return 100 * editDistance(r, h) / r.length;
}

double r1(double v) => (v * 10).round() / 10;

final _japanese = RegExp(r'[぀-ヿ一-鿿]');
final _vietnamese = RegExp(
  r'[ăâđêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ]',
  caseSensitive: false,
);

// ---- meetings from the sample speech ----

late Map<String, dynamic> manifest;

Future<Meeting> meetingFrom(
  String file, {
  required String name,
  required String lang,
  String project = '',
  String micMode = 'near',
  bool clean = true,
  List<LangSwitch> switches = const [],
}) async {
  final m = await Store.i.create(
    name: name,
    project: project,
    language: lang,
    micMode: micMode,
    cleanAudio: clean,
  );
  final path = '${m.folder}/audio/part-000.wav';
  await File(path).writeAsBytes(await _get('/files/$file'), flush: true);
  m.durationSec = wavSeconds(path);
  m.langSwitches.addAll(switches);
  await Store.i.save(m);
  return m;
}

Future<(List<Segment>, double)> transcribe(Meeting m, Map<String, Engine> plan) async {
  while (TranscribeJob.current.value != null) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  final sw = Stopwatch()..start();
  await TranscribeJob.start(m, plan);
  sw.stop();
  return (await Store.i.transcript(m), sw.elapsedMilliseconds / 1000);
}

String joined(List<Segment> s) => s.map((x) => x.text).join(' ');

Meeting? mixedMeeting;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUpAll(() async {
    FlutterForegroundTask.initCommunicationPort();
    initKeepAlive();
    registerModelLicenses();
    await Settings.init();
    await DeviceAudio.load();
    Words.load();
    Stats.load();
    await I18n.load('vi');
    await Store.init();
    await Legal.accept();
    await Settings.setSetupSeen(true);
    await Settings.setMyLanguages(['vi', 'ja']);
    await Settings.setMeetingLanguage('vi');
    await Stats.setEnabled(true);
    manifest = jsonDecode(await _getText('/files/manifest.json')) as Map<String, dynamic>;
    final d = DeviceAudio.current;
    await report('device', {
      ...d.toMap(),
      'tier': d.tier.name,
      'nearPlan': micPlan(d, MicMode.near).toString(),
      'farPlan': micPlan(d, MicMode.far).toString(),
    });
  });

  testWidgets('packs install like on a phone', (tester) async {
    for (final p in [packVi, packDolphin]) {
      final sw = Stopwatch()..start();
      if (!Packs.installed(p)) await Packs.install(p);
      await report('pack', {
        'id': p.id,
        'installed': Packs.installed(p),
        'seconds': sw.elapsedMilliseconds / 1000,
      });
      expect(Packs.installed(p), isTrue);
    }
  }, timeout: const Timeout(Duration(minutes: 30)));

  testWidgets('record with the in-meeting language button', (tester) async {
    await _getText('/adb/grant');
    // With words shown while recording, to check it doesn't upset it.
    await Settings.setLiveText(true);
    await tester.pumpWidget(const LiteApp(accepted: true));
    await settle(tester, 2);
    await openScreen(tester, const RecordScreen());
    await shot(tester, 'record_form_vi');
    await tapInList(tester, find.byIcon(Icons.mic));
    await settle(tester, 2);
    // The battery question comes once; answer "later".
    final later = find.text(t('record.later'));
    if (later.evaluate().isNotEmpty) {
      await tester.tap(later.first);
      await settle(tester, 2);
    }
    final started = LiteRecorder.active.value;
    await settle(tester, 4);
    final adWhileRecording = find.byKey(const Key('ad_banner'), skipOffstage: false).evaluate().length;
    await shot(tester, 'recording_vi');
    await tester.tap(find.text('VI').first);
    await settle(tester, 4);
    await shot(tester, 'recording_ja');
    await tester.tap(find.text('JA').first);
    await settle(tester, 3);
    await tester.tap(find.byIcon(Icons.stop).first);
    await settle(tester, 4);
    await shot(tester, 'after_recording');
    final list = await Store.i.list();
    final m = list.first;
    final parts = Store.i.audioParts(m);
    final secs = parts.fold<double>(0, (s, f) => s + wavSeconds(f.path));
    final gaps = Stats.counts.entries
        .where((e) => e.key.startsWith('${StatKey.recordGaps.name}|'))
        .map((e) => '${e.key}=${e.value}')
        .toList();
    await report('recording', {
      'started': started,
      'micSource': m.micSource,
      'micMode': m.micMode,
      'parts': parts.length,
      'audioSeconds': r1(secs),
      'durationSec': r1(m.durationSec),
      'switches': [for (final s in m.langSwitches) '${s.lang}@${r1(s.at)}'],
      'gaps': gaps,
      'adWhileRecording': adWhileRecording,
    });
    await backHome(tester);
    expect(adWhileRecording, 0);
    expect(started, isTrue);
    expect(m.langSwitches.map((s) => s.lang).toList(), ['ja', 'vi']);
    expect(parts, isNotEmpty);
    expect(secs, greaterThan(8));
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('Vietnamese–Japanese–Vietnamese meeting and own words', (tester) async {
    final mixed = manifest['mixed'] as Map<String, dynamic>;
    final segs = (mixed['segments'] as List).cast<Map<String, dynamic>>();
    final switches = [
      LangSwitch((segs[1]['start'] as num).toDouble() - 0.4, 'ja'),
      LangSwitch((segs[2]['start'] as num).toDouble() - 0.4, 'vi'),
    ];
    const plan = {'vi': Engine.vi, 'ja': Engine.dolphin};
    final m = await meetingFrom('mixed.wav',
        name: 'Hop Viet Nhat', lang: 'vi', project: 'DuAnA', switches: switches);
    final (out, took) = await transcribe(m, plan);
    mixedMeeting = m;
    final parts = <Map<String, Object?>>[];
    for (final ref in segs) {
      final a = (ref['start'] as num).toDouble() - 0.6;
      final b = (ref['end'] as num).toDouble() + 0.6;
      final mine = out.where((s) => s.start >= a && s.start < b).toList();
      final text = joined(mine);
      final lang = ref['lang'] as String;
      parts.add({
        'lang': lang,
        'labels': mine.map(m.segLang).toSet().toList(),
        'script': lang == 'ja' ? _japanese.hasMatch(text) : _vietnamese.hasMatch(text),
        if (lang == 'vi') 'wer': r1(wer(ref['text'] as String, text)),
        'cer': r1(cer(ref['text'] as String, text)),
        'ref': ref['text'],
        'hyp': text,
      });
    }
    await report('mixed', {'seconds': took, 'parts': parts});
    for (final p in parts) {
      expect(p['labels'], [p['lang']], reason: 'language label');
      expect(p['script'], isTrue, reason: 'text in the right script');
    }

    // Own words: one for all meetings, one only for project DuAnA.
    final viWords = norm(joined(out.where((s) => m.segLang(s) == 'vi').toList()))
        .split(' ')
        .where((w) => w.length >= 3 && !RegExp(r'\d').hasMatch(w))
        .toSet()
        .toList();
    expect(viWords.length, greaterThan(3));
    final wAll = viWords[1];
    final wProject = viWords[viWords.length - 2];
    await Words.put('', WordList(fixes: [WordFix(wAll, 'GAMBARU')]));
    await Words.put('DuAnA', WordList(fixes: [WordFix(wProject, 'Tokutei')]));
    final a = await meetingFrom('mixed.wav',
        name: 'Tu rieng A', lang: 'vi', project: 'DuAnA', switches: switches);
    final b = await meetingFrom('mixed.wav',
        name: 'Tu rieng B', lang: 'vi', project: 'DuAnB', switches: switches);
    final (outA, _) = await transcribe(a, plan);
    final (outB, _) = await transcribe(b, plan);
    final origA = joined(await Store.i.transcript(a, original: true));
    final textA = joined(outA);
    final textB = joined(outB);
    final words = {
      'allMeetings': '$wAll -> GAMBARU',
      'projectA': '$wProject -> Tokutei',
      'A_has_GAMBARU': textA.contains('GAMBARU'),
      'A_has_Tokutei': textA.contains('Tokutei'),
      'B_has_GAMBARU': textB.contains('GAMBARU'),
      'B_has_Tokutei': textB.contains('Tokutei'),
      'original_untouched': !origA.contains('GAMBARU') && !origA.contains('Tokutei'),
    };
    await report('words', words);
    await Words.put('', WordList());
    await Words.put('DuAnA', WordList());
    expect(words['A_has_GAMBARU'], isTrue);
    expect(words['A_has_Tokutei'], isTrue);
    expect(words['B_has_GAMBARU'], isTrue);
    expect(words['B_has_Tokutei'], isFalse);
    expect(words['original_untouched'], isTrue);
  }, timeout: const Timeout(Duration(minutes: 30)));

  testWidgets('live text from a recording as it grows', (tester) async {
    final mixed = manifest['mixed'] as Map<String, dynamic>;
    final segs = (mixed['segments'] as List).cast<Map<String, dynamic>>();
    final m = await Store.i.create(name: 'Chu khi ghi', project: 'DuAnA', language: 'vi');
    m.langSwitches.addAll([
      LangSwitch((segs[1]['start'] as num).toDouble() - 0.4, 'ja'),
      LangSwitch((segs[2]['start'] as num).toDouble() - 0.4, 'vi'),
    ]);
    await Store.i.save(m);
    // The sample speech, written into the meeting's part file half a
    // second at a time, as the recorder would.
    final tmp = File('${m.folder}/src.wav')..writeAsBytesSync(await _get('/files/mixed.wav'));
    final pcm = toPcm16(readWavSamples(tmp.path));
    tmp.deleteSync();
    final dir = Directory('${m.folder}/audio')..createSync(recursive: true);
    final part = File('${dir.path}/part-001.wav')..writeAsBytesSync(Uint8List(44));
    final live = LiveCaptions(m, dir.path);
    await live.start();
    final sw = Stopwatch()..start();
    var maxBacklog = 0.0;
    const step = sampleRate; // half a second of 16-bit samples
    for (var i = 0; i < pcm.length; i += step) {
      part.writeAsBytesSync(pcm.sublist(i, math.min(pcm.length, i + step)), mode: FileMode.append, flush: true);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      maxBacklog = math.max(maxBacklog, live.backlog);
    }
    final fed = sw.elapsedMilliseconds / 1000;
    while (live.backlog > 0.1 && sw.elapsedMilliseconds < (fed + 30) * 1000) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    final waitAfter = sw.elapsedMilliseconds / 1000 - fed;
    final lines = live.lines.value;
    final state = live.state.value;
    await live.stop();
    final parts = <Map<String, Object?>>[];
    for (final ref in segs) {
      final a = (ref['start'] as num).toDouble() - 0.6;
      final b = (ref['end'] as num).toDouble() + 0.6;
      final text = lines.where((l) => l.start >= a && l.start < b).map((l) => l.text).join(' ');
      final lang = ref['lang'] as String;
      parts.add({
        'lang': lang,
        'labels': lines.where((l) => l.start >= a && l.start < b).map((l) => l.lang).toSet().toList(),
        if (lang == 'vi') 'wer': r1(wer(ref['text'] as String, text)),
        'cer': r1(cer(ref['text'] as String, text)),
        'hyp': text,
      });
    }
    await report('live', {
      'state': state.name,
      'lines': lines.length,
      'audioSeconds': r1(pcm.length / 2 / sampleRate),
      'maxBacklog': r1(maxBacklog),
      'secondsAfterEnd': r1(waitAfter),
      'parts': parts,
    });
    await Store.i.deleteMeetingFolder(m);
    expect(state, LiveState.on);
    expect(lines, isNotEmpty);
    for (final p in parts) {
      expect(p['labels'], [p['lang']]);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('search a project and hear the line; edits go to the dictionary', (tester) async {
    final m = mixedMeeting!;
    final segs = await Store.i.transcript(m);
    final word = norm(segs.first.text).split(' ').firstWhere((w) => w.length >= 4);
    final hits = await searchMeetings(word, project: 'DuAnA');
    await tester.pumpWidget(const LiteApp(accepted: true));
    await settle(tester, 2);
    await openScreen(tester, const SearchScreen(project: 'DuAnA'));
    await tester.enterText(find.byType(TextField).first, word);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester, 3);
    await shot(tester, 'search_results');
    await tester.tap(find.byIcon(Icons.play_circle_outline).first);
    await settle(tester, 3);
    final playing = LinePlayer.i.now.value;
    await shot(tester, 'search_playing');
    final heard = playing == null ? -1.0 : playing.seconds;
    await LinePlayer.i.stop();
    await backHome(tester);

    // A hand edit of a word, then "Project DuAnA" in the question.
    await openScreen(tester, MeetingScreen(meeting: m));
    final i = segs.indexWhere((s) => m.segLang(s) == 'vi' && s.text.split(' ').length >= 4);
    final before = segs[i].text;
    final w = before.split(' ')[2];
    final after = before.replaceFirst(w, 'Ikusei');
    // The time above the line opens the editor (the text itself selects).
    await tester.tap(find.textContaining(clock(segs[i].start)).first);
    await settle(tester, 2);
    await tester.enterText(find.byType(TextField).last, after);
    await tester.tap(find.text(t('meeting.save')));
    await settle(tester, 2);
    final asked = find.text(t('fix.title')).evaluate().isNotEmpty;
    await shot(tester, 'fix_offer');
    await tester.tap(find.text(t('fix.project', {'project': 'DuAnA'})));
    await settle(tester, 2);
    final list = Words.of('DuAnA');
    final saved = list.fixes.any((f) => f.to == 'Ikusei') || list.words.contains('Ikusei');
    await report('search_fix', {
      'word': word,
      'hits': hits.length,
      'hitsInOtherProjects': hits.where((h) => h.meeting.project != 'DuAnA').length,
      'played': playing != null,
      'playedAt': r1(heard),
      'lineStart': hits.isEmpty ? null : r1(hits.first.segment.start),
      'fixAsked': asked,
      'fixSaved': saved,
      'fix': [for (final f in list.fixes) '${f.from} -> ${f.to}'],
    });
    await Words.put('DuAnA', WordList());
    await backHome(tester);
    expect(hits, isNotEmpty);
    expect(playing, isNotNull);
    expect(asked, isTrue);
    expect(saved, isTrue);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('backup and ads in settings; test ad on the list', (tester) async {
    await tester.pumpWidget(const LiteApp(accepted: true));
    // Google's test banner needs consent settled and a network answer.
    for (var i = 0; i < 40 && find.byKey(const Key('ad_banner')).evaluate().isEmpty; i++) {
      await settle(tester, 0.5);
    }
    final banner = find.byKey(const Key('ad_banner')).evaluate().isNotEmpty;
    await shot(tester, 'home_ad');
    await openScreen(tester, const SettingsScreen());
    await tapInList(tester, find.byKey(const Key('settings_backup')));
    await settle(tester, 2);
    final connect = find.byKey(const Key('backup_connect')).evaluate().isNotEmpty;
    await shot(tester, 'backup');
    nav(tester).pop();
    await settle(tester, 1);
    await tapInList(tester, find.byKey(const Key('settings_remove_ads')));
    await settle(tester, 1);
    await shot(tester, 'settings_ads');
    await report('ads_backup', {
      'adsReady': Ads.ready.value,
      'bannerOnList': banner,
      'removeAds': RemoveAds.i.state.name,
      'backupConnectButton': connect,
    });
    await backHome(tester);
    expect(connect, isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('send report by email', (tester) async {
    if (!full || DeviceAudio.current.sdk < 26) {
      await report('email', {'skipped': 'Android ${DeviceAudio.current.sdk}'});
      return;
    }
    final apps = await _getText('/adb/mail_apps');
    final hasGmail = apps.contains('com.google.android.gm');
    await tester.pumpWidget(const LiteApp(accepted: true));
    await settle(tester, 2);
    await Clipboard.setData(const ClipboardData(text: ''));

    // When a mail app opens, the app is in the background and draws no
    // frames, so the test waits in real time, looks at the phone's screen,
    // then brings the app back before pumping again.
    Future<void> press({bool opensMail = false, String? screen}) async {
      await openScreen(tester, const StatsScreen());
      await tapInList(tester, find.byIcon(Icons.outgoing_mail));
      await settle(tester, 2);
      await tester.tap(find.text(t('stats.confirm_yes')));
      if (!opensMail) {
        // The message shows for a few seconds only.
        await settle(tester, 1);
        return;
      }
      await tester.pump(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(seconds: 6));
      if (screen != null) {
        // A real mail app stays open: look at it, then close it.
        await _getText('/adb/screencap/$screen');
        await _getText('/adb/back');
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      await _getText('/adb/front');
      await Future<void>.delayed(const Duration(seconds: 2));
      await settle(tester, 2);
    }

    // 0. The phone's own mail app (Gmail on Google images): what it shows.
    var gmailOpened = false;
    if (hasGmail) {
      await press(opensMail: true, screen: 'email_gmail');
      gmailOpened = find.text(t('stats.mail_opened')).evaluate().isNotEmpty;
      await backHome(tester);
      await _getText('/adb/gmail_off');
    }

    // 1. No mail app on the phone: the letter is copied instead.
    await press();
    await shot(tester, 'email_no_app');
    final noApp = find.text(t('stats.no_mail', {'email': supportEmail})).evaluate().isNotEmpty;
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    await backHome(tester);

    // 2. With a mail app: it opens with everything filled in.
    final install = await _getText('/adb/fake_mail');
    await press(opensMail: true);
    final opened = find.text(t('stats.mail_opened')).evaluate().isNotEmpty;
    final seen = await _getText('/adb/mail_seen');
    final log = await _getText('/adb/logcat_mail');
    await backHome(tester);
    if (hasGmail) await _getText('/adb/gmail_on');
    final subject = t('stats.share_subject');
    final result = {
      'mailAppsBefore': apps.isEmpty ? '(none)' : apps,
      if (hasGmail) 'gmail_opened_message': gmailOpened,
      'noApp_message': noApp,
      'noApp_copied': clip.contains(supportEmail) && clip.contains(subject) && clip.contains('meetings'),
      'fakeMailInstall': install.split('\n').last,
      'opened_message': opened,
      'mail_to': seen.contains('to=$supportEmail'),
      'mail_mailto': seen.contains('data=mailto:'),
      'mail_subject': seen.contains('subject=$subject'),
      'mail_body_has_counts': seen.contains('meetings'),
      'logcat': log,
      'mail_seen': seen.length > 1500 ? '${seen.substring(0, 1500)}…' : seen,
    };
    await report('email', result);
    expect(result['noApp_message'], isTrue);
    expect(result['noApp_copied'], isTrue);
    expect(result['mail_to'], isTrue);
    expect(result['mail_subject'], isTrue);
    expect(result['mail_body_has_counts'], isTrue);
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('simulated meeting room: near vs far, cleaned vs original', (tester) async {
    if (!full) {
      await report('room', {'skipped': 'short run'});
      return;
    }
    const configs = [
      ('original', 'near', false),
      ('near_clean', 'near', true),
      ('far_clean', 'far', true),
    ];
    for (final s in (manifest['sets'] as List).cast<Map<String, dynamic>>()) {
      final lang = s['lang'] as String;
      final refs = (s['refs'] as List).cast<String>();
      final ref = refs.join(' ');
      for (final (name, mode, clean) in configs) {
        final before = Stats.counts.entries
            .where((e) => e.key.startsWith('${StatKey.denoiseSkipped.name}|'))
            .fold<int>(0, (n, e) => n + e.value);
        final m = await meetingFrom(s['file'] as String,
            name: 'Phong ${s['cond']} $name', lang: lang, micMode: mode, clean: clean);
        final (out, took) = await transcribe(
          m,
          {lang: lang == 'vi' ? Engine.vi : Engine.dolphin},
        );
        final after = Stats.counts.entries
            .where((e) => e.key.startsWith('${StatKey.denoiseSkipped.name}|'))
            .fold<int>(0, (n, e) => n + e.value);
        final hyp = joined(out);
        // The engine's own words, before wrong-alphabet words were taken out.
        final raw = joined(await Store.i.transcript(m, original: true));
        await report('room', {
          'lang': lang,
          'cond': s['cond'],
          'config': name,
          if (lang == 'vi') 'wer': r1(wer(ref, hyp)),
          'cer': r1(cer(ref, hyp)),
          if (filtersScripts(lang)) ...{
            'cer_raw': r1(cer(ref, raw)),
            'foreign_raw': foreignLetters(raw, lang),
            'foreign': foreignLetters(hyp, lang),
          },
          'audioSeconds': s['seconds'],
          'seconds': took,
          'denoiseSkipped': after > before,
          'hyp': hyp.length > 600 ? '${hyp.substring(0, 600)}…' : hyp,
        });
        await Store.i.deleteMeetingFolder(m);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 150)));

  testWidgets('screens in right-to-left and tall scripts', (tester) async {
    final problems = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => problems.add('${I18n.current.value}: ${d.exceptionAsString().split('\n').first}');
    try {
      await tester.pumpWidget(const LiteApp(accepted: true));
      await settle(tester, 2);
      const langsToCheck = ['ar', 'my', 'ur', 'th', 'km', 'lo', 'si', 'hi', 'ta', 'ja', 'vi'];
      for (final code in langsToCheck) {
        await I18n.load(code);
        await settle(tester, 2);
        final rtl = Directionality.of(tester.element(find.byType(Scaffold).first)) == TextDirection.rtl;
        await shot(tester, 'home_$code');
        await openScreen(tester, const RecordScreen());
        await shot(tester, 'record_$code');
        await backHome(tester);
        if (mixedMeeting != null) {
          await openScreen(tester, MeetingScreen(meeting: mixedMeeting!));
          await shot(tester, 'meeting_$code');
          await backHome(tester);
        }
        if (code == 'ar' || code == 'my') {
          await openScreen(tester, const SettingsScreen());
          await shot(tester, 'settings_$code');
          await backHome(tester);
        }
        await report('screens', {
          'lang': code,
          'rtl': rtl,
          'problems': problems.where((p) => p.startsWith('$code:')).toList(),
        });
      }
      await I18n.load('vi');
      await settle(tester, 1);
    } finally {
      FlutterError.onError = old;
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
