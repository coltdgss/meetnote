import 'package:just_audio/just_audio.dart';

/// Length of an audio file in whole seconds, read by the system player, or
/// 0 when it cannot be read. Used for imported files, whose length is not
/// known from recording, so a long one can be transcribed in parts.
Future<int> audioDurationSec(String path) async {
  final player = AudioPlayer();
  try {
    final d = await player
        .setFilePath(path)
        .timeout(const Duration(seconds: 15));
    return d?.inSeconds ?? 0;
  } catch (_) {
    return 0;
  } finally {
    await player.dispose();
  }
}
