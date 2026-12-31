// Guards the promise in the privacy policy: recordings and transcripts never
// reach ad, analytics or tracking code, and the app only downloads.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote_lite/drive_net.dart';
import 'package:meetnote_lite/net.dart';

/// Packages that collect data or show ads. Adding one must be a deliberate,
/// reviewed change to this list, the privacy policy and docs/DATA_AND_ADS.md.
///
/// google_mobile_ads left this list on purpose (Dec 2026) for light ads,
/// with privacy policy section 9, Play data safety and docs/DATA_AND_ADS.md
/// updated together; test/ads_test.dart keeps it away from recordings.
const bannedPackages = [
  'firebase_analytics', 'firebase_crashlytics',
  'firebase_core', 'firebase_messaging', 'facebook_app_events',
  'applovin_max', 'unity_ads_plugin', 'ironsource_mediation', 'appsflyer_sdk',
  'adjust_sdk', 'amplitude_flutter', 'mixpanel_flutter', 'sentry_flutter',
  'onesignal_flutter', 'google_analytics', 'advertising_id',
  'app_tracking_transparency', 'branch_sdk',
];

void main() {
  test('no analytics or tracking package is in the app', () {
    final lock = File('pubspec.lock').readAsStringSync();
    for (final p in bannedPackages) {
      expect(RegExp('^  $p:', multiLine: true).hasMatch(lock), isFalse,
          reason: '$p would send data off the phone');
    }
  });

  test('only lib/net.dart and lib/drive_net.dart talk to the network', () {
    final pattern = RegExp(
      r"package:http/|HttpClient|Socket\.|WebSocket|package:dio|package:web_socket",
    );
    const doors = {'lib/net.dart', 'lib/drive_net.dart'};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || doors.contains(path)) continue;
      expect(pattern.hasMatch(f.readAsStringSync()), isFalse,
          reason: '${f.path} must go through Net');
    }
  });

  test('network is limited to two download hosts', () {
    expect(Net.allowedHosts, {'github.com', 'fonts.gstatic.com'});
    final src = File('lib/net.dart').readAsStringSync();
    expect(src.contains("'POST'") || src.contains('http.post'), isFalse);
  });

  test("Drive backup reaches only Google's Drive API, and only its own files", () {
    final src = File('lib/drive_net.dart').readAsStringSync();
    expect(DriveApi.host, 'www.googleapis.com');
    expect(DriveApi.scope, 'https://www.googleapis.com/auth/drive.file');
    expect(RegExp(r'https://[a-z.]+').allMatches(src).map((m) => m[0]).toSet(),
        {'https://www.googleapis.com'});
    expect(src.contains('Uri.https(host'), isTrue);
    // Nothing but the backup itself uses it.
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path == 'lib/drive_backup.dart' || path == 'lib/drive_net.dart') continue;
      expect(f.readAsStringSync().contains('drive_net.dart'), isFalse, reason: path);
    }
    // The only Google permission asked for is drive.file.
    final scopes = RegExp(r'auth/[a-z.]+').allMatches(
      Directory('lib').listSync(recursive: true).whereType<File>().map((f) => f.readAsStringSync()).join(),
    ).map((m) => m[0]).toSet();
    expect(scopes, {'auth/drive.file'});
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
