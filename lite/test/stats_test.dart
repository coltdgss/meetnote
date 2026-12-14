import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/legal.dart' show supportEmail;
import 'package:meetnote_lite/models.dart';
import 'package:meetnote_lite/settings.dart';
import 'package:meetnote_lite/stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Settings.init();
    Stats.load();
  });

  test('nothing is counted until the user turns statistics on', () async {
    expect(Settings.statsEnabled, isFalse);
    await Stats.add(StatKey.meetings, lang: 'vi', engine: 'os');
    expect(Stats.counts, isEmpty);
    expect(Settings.statsJson, isEmpty);
  });

  test('counts add up per language and engine', () async {
    await Stats.setEnabled(true);
    await Stats.add(StatKey.meetings, lang: 'vi', engine: 'os');
    await Stats.add(StatKey.meetings, lang: 'vi', engine: 'os');
    await Stats.add(StatKey.seconds, lang: 'ja', engine: 'qwen', by: 90);
    expect(Stats.counts['meetings|vi|os|'], 2);
    expect(Stats.counts['seconds|ja|qwen|'], 90);
    expect(Stats.since, Stats.today());
    // Survives a restart.
    Stats.load();
    expect(Stats.counts['meetings|vi|os|'], 2);
  });

  test('turning off deletes everything', () async {
    await Stats.setEnabled(true);
    await Stats.add(StatKey.manualEdits, lang: 'vi');
    await Stats.setEnabled(false);
    expect(Stats.counts, isEmpty);
    expect(Settings.statsJson, isEmpty);
  });

  test('unknown languages, engines and error kinds are dropped', () {
    expect(Stats.keyFor(StatKey.meetings, lang: 'Tanaka', engine: 'Tokutei'),
        'meetings|||');
    expect(Stats.keyFor(StatKey.errors, kind: 'transcribe.Hop voi anh Tanaka'),
        'errors|||');
    expect(Stats.keyFor(StatKey.errors, kind: 'transcribe.StateError'),
        'errors|||transcribe.StateError');
  });

  test('an error is counted by its type, never its message', () async {
    await Stats.setEnabled(true);
    await Stats.error('transcribe', StateError('Họp với anh Tanaka.wav'));
    await Stats.error('pack', const FileSystemException('/data/Họp Tokutei'));
    final r = Stats.report(appVersion: '1.0.0');
    expect(r, contains('transcribe.StateError'));
    expect(r, contains('pack.FileSystemException'));
    expect(r, isNot(contains('Tanaka')));
    expect(r, isNot(contains('Tokutei')));
    expect(r, isNot(contains('.wav')));
  });

  test('the report never holds text, even if the store was tampered with', () {
    final r = Stats.report(
      appVersion: '1.0.0',
      since: '2026-12-14',
      counts: {
        'meetings|vi|os|': 3,
        'manualEdits|ja||': 2,
        'meetings|Họp với Tanaka|os|': 5,
        'Tokutei|vi||': 1,
        'errors|||transcribe.secret meeting name': 1,
        'free text with spaces': 9,
      },
    );
    final j = jsonDecode(r) as Map<String, dynamic>;
    expect(j.keys.toSet(), {'app', 'since', 'until', 'counts'});
    final rows = (j['counts'] as List).cast<Map<String, dynamic>>();
    expect(rows.length, 2);
    for (final row in rows) {
      expect(row.keys.toSet().difference({'what', 'lang', 'engine', 'kind', 'n'}),
          isEmpty);
      expect(row['n'], isA<int>());
    }
    for (final bad in ['Tanaka', 'Tokutei', 'secret', 'free text']) {
      expect(r, isNot(contains(bad)));
    }
    // Only letters, digits and a few signs: no sentence can fit.
    final values = rows.expand((row) => row.values).whereType<String>();
    for (final v in values) {
      expect(RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(v), isTrue, reason: v);
    }
  });

  test('the report carries the day only, no time', () {
    final r = Stats.report(appVersion: '1.0.0', since: '2026-12-14', counts: {});
    final j = jsonDecode(r) as Map<String, dynamic>;
    expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(j['until'] as String), isTrue);
    expect(r, isNot(contains(':00')));
  });

  test('minutes are split by the language changes', () {
    final m = Meeting(
      id: 'x',
      folder: '/tmp/x',
      name: '',
      created: DateTime(2026, 12, 14),
      language: 'vi',
      durationSec: 600,
    );
    m.switchLanguage(120, 'ja');
    m.switchLanguage(300, 'vi');
    final s = secondsPerLanguage(m);
    expect(s['vi'], 420);
    expect(s['ja'], 180);
  });

  test('statistics code never touches the network', () {
    final src = File('lib/stats.dart').readAsStringSync() +
        File('lib/screens/stats_screen.dart').readAsStringSync();
    expect(src.contains('Net.'), isFalse);
    expect(src.contains('http'), isFalse);
  });

  test('the report only opens the user\'s mail app, to our support address', () {
    final screen = File('lib/screens/stats_screen.dart').readAsStringSync();
    expect(screen.contains('Native.emailReport(supportEmail'), isTrue);
    expect(supportEmail, 'support@wtemple.app');
    final kt = File(
      'android/app/src/main/kotlin/com/meetnote/lite/MainActivity.kt',
    ).readAsStringSync();
    expect(kt.contains('ACTION_SENDTO'), isTrue);
    expect(kt.contains('"mailto:"'), isTrue);
  });

  test('policy and terms name the contact and leave no contact blank', () {
    for (final f in ['privacy_vi', 'privacy_en', 'terms_vi', 'terms_en']) {
      final s = File('assets/legal/$f.md').readAsStringSync();
      expect(s.contains(supportEmail), isTrue, reason: f);
      expect(s.contains('EMAIL LIÊN HỆ'), isFalse, reason: f);
      expect(s.contains('CONTACT EMAIL'), isFalse, reason: f);
    }
  });
}
