// The promise in the privacy policy: recordings and transcripts never reach
// the ad SDK, and ads never show while recording.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/ads/ad_ids.dart';

Iterable<File> dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String unix(File f) => f.path.replaceAll(r'\', '/');

void main() {
  test('the ad code cannot reach meetings, transcripts or backups', () {
    const allowed = [
      'dart:',
      'package:flutter/',
      'package:material_ui/',
      'package:google_mobile_ads/',
      'package:in_app_purchase/',
      'package:shared_preferences/',
      'ad_ids.dart',
      'ads.dart',
      'ad_banner.dart',
      'remove_ads.dart',
      '../recording_now.dart',
    ];
    for (final f in dartFiles('lib/ads')) {
      for (final m in RegExp(r'''^(?:import|export) '([^']+)';''', multiLine: true)
          .allMatches(f.readAsStringSync())) {
        final uri = m[1]!;
        expect(allowed.any((a) => a.endsWith('/') || a.endsWith(':') ? uri.startsWith(a) : uri == a), isTrue,
            reason: '${unix(f)} imports $uri');
      }
    }
  });

  test('the ad and purchase SDKs are used only inside lib/ads', () {
    for (final f in dartFiles('lib')) {
      if (unix(f).startsWith('lib/ads/')) continue;
      final src = f.readAsStringSync();
      expect(src.contains('package:google_mobile_ads'), isFalse, reason: unix(f));
      expect(src.contains('package:in_app_purchase'), isFalse, reason: unix(f));
    }
  });

  test('banners only on the meetings list and the packs screen', () {
    final users = dartFiles('lib')
        .where((f) => !unix(f).startsWith('lib/ads/') && f.readAsStringSync().contains('AdBanner('))
        .map(unix)
        .toSet();
    expect(users, {'lib/screens/home.dart', 'lib/screens/packs_screen.dart'});
    final banner = File('lib/ads/ad_banner.dart').readAsStringSync();
    expect(banner, contains('recordingNow.value == null'), reason: 'hidden while recording');
  });

  test('ads ask for nothing about the user or the content', () {
    final src = dartFiles('lib/ads').map((f) => f.readAsStringSync()).join();
    expect(src, contains('nonPersonalizedAds: true'));
    for (final w in ['keywords', 'contentUrl', 'neighboringContentUrls', 'extras']) {
      expect(src.contains('$w:'), isFalse, reason: w);
    }
  });

  test('this build uses Google test ids until real ones are given', () {
    expect(AdIds.banner, 'ca-app-pub-3940256099942544/9214589741');
    expect(AdIds.isTest, isTrue);
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('ca-app-pub-3940256099942544~3347511713'));
  });
}
