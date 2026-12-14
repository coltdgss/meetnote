// Guards the promise in the privacy policy: recordings and transcripts never
// reach ad, analytics or tracking code, and the app only downloads.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/net.dart';

/// Packages that collect data or show ads. Adding one must be a deliberate,
/// reviewed change to this list, the privacy policy and docs/DATA_AND_ADS.md.
const bannedPackages = [
  'google_mobile_ads', 'firebase_analytics', 'firebase_crashlytics',
  'firebase_core', 'firebase_messaging', 'facebook_app_events',
  'applovin_max', 'unity_ads_plugin', 'ironsource_mediation', 'appsflyer_sdk',
  'adjust_sdk', 'amplitude_flutter', 'mixpanel_flutter', 'sentry_flutter',
  'onesignal_flutter', 'google_analytics', 'advertising_id',
  'app_tracking_transparency', 'branch_sdk',
];

void main() {
  test('no ad, analytics or tracking package is in the app', () {
    final lock = File('pubspec.lock').readAsStringSync();
    for (final p in bannedPackages) {
      expect(RegExp('^  $p:', multiLine: true).hasMatch(lock), isFalse,
          reason: '$p would send data off the phone');
    }
  });

  test('only lib/net.dart talks to the network', () {
    final pattern = RegExp(
      r"package:http/|HttpClient|Socket\.|WebSocket|package:dio|package:web_socket",
    );
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('net.dart')) continue;
      expect(pattern.hasMatch(f.readAsStringSync()), isFalse,
          reason: '${f.path} must go through Net');
    }
  });

  test('network is limited to two download hosts', () {
    expect(Net.allowedHosts, {'github.com', 'fonts.gstatic.com'});
    final src = File('lib/net.dart').readAsStringSync();
    expect(src.contains("'POST'") || src.contains('http.post'), isFalse);
  });

  test('Android: no ad ID, no cloud backup', () {
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m, contains('com.google.android.gms.permission.AD_ID" tools:node="remove"'));
    expect(m, contains('android:allowBackup="false"'));
    expect(m, contains('@xml/data_extraction_rules'));
  });

  test('legal texts ship with the app', () {
    for (final n in ['privacy_vi', 'privacy_en', 'terms_vi', 'terms_en']) {
      expect(File('assets/legal/$n.md').existsSync(), isTrue);
    }
  });
}
