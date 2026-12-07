import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../platform.dart';
import '../version.dart';
import 'http_util.dart';

/// A newer build of the app published on GitHub.
class AppUpdate {
  const AppUpdate({required this.build, required this.url});
  final int build;

  /// The release page to download it from.
  final String url;
}

/// Looks for a newer build in the app's own GitHub release (latest-build
/// for phones, latest-windows for Windows). Nothing is sent but the
/// request for the public release page; no data leaves the device.
class UpdateCheck {
  UpdateCheck._();
  static final UpdateCheck instance = UpdateCheck._();

  static const _repo = 'coltdgss/meetnote';
  static const _lastKey = 'updateCheckedAt';

  String get releaseTag => isDesktop ? 'latest-windows' : 'latest-build';

  String get releaseUrl =>
      'https://github.com/$_repo/releases/tag/$releaseTag';

  /// The newer build, or null when this one is the latest, when this app
  /// was built by hand, or when the check fails (it never shows an error).
  /// With [daily], checks at most once a day.
  Future<AppUpdate?> check({bool daily = false, int build = appBuild}) async {
    if (build <= 0) return null;
    try {
      if (daily) {
        final p = await SharedPreferences.getInstance();
        final last = p.getInt(_lastKey) ?? 0;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - last < const Duration(hours: 20).inMilliseconds) return null;
        await p.setInt(_lastKey, now);
      }
      final r = await httpClient
          .get(
            Uri.parse(
              'https://api.github.com/repos/$_repo/releases/tags/$releaseTag',
            ),
            headers: {'accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final latest = releaseBuild(j is Map ? '${j['body'] ?? ''}' : '');
      if (latest == null || latest <= build) return null;
      return AppUpdate(build: latest, url: releaseUrl);
    } catch (_) {
      return null;
    }
  }
}

/// The build number written in a release's notes ("Build: 57").
int? releaseBuild(String body) {
  final m = RegExp(r'Build:\s*(\d+)').firstMatch(body);
  return m == null ? null : int.tryParse(m.group(1)!);
}
