import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What Google Play says about a newer version of this app.
enum PlayUpdateState {
  available,
  latest,

  /// This copy did not come from Google Play, so nobody can tell.
  elsewhere,

  /// Google Play gave no answer.
  failed,
}

/// Looks for a newer version on Google Play, for the commercial edition
/// (PlayUpdate.kt). The personal edition uses UpdateCheck instead.
class PlayUpdate {
  PlayUpdate._();

  static const _channel = MethodChannel('meetnote/play_update');

  /// The app's page on Google Play, where the update is installed.
  static final page = Uri.parse(
    'https://play.google.com/store/apps/details?id=com.gsslabs.meetnote',
  );

  static Future<PlayUpdateState> check() async {
    try {
      final r = await _channel
          .invokeMethod<String>('check')
          .timeout(const Duration(seconds: 20));
      return PlayUpdateState.values.asNameMap()[r] ?? PlayUpdateState.failed;
    } catch (e) {
      debugPrint('play update: $e');
      return PlayUpdateState.failed;
    }
  }
}
