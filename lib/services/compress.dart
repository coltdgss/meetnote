/// Shrinks a meeting's raw WAV once it is no longer needed as WAV.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../platform.dart';
import '../storage.dart';
import 'audio_clip.dart';

const _channel = MethodChannel('meetnote/audio');

/// Whether [m]'s recording should be compressed now: a WAV written while
/// transcribing live, with nothing left to transcribe from it.
bool shouldCompress(Meeting m) =>
    m.audioFile.endsWith('.wav') && !m.livePending && m.liveGaps.isEmpty;

/// Re-encodes [m]'s WAV (about 115 MB an hour) as Opus (about 11 MB an
/// hour) on the phone, points the meeting at the new file and deletes the
/// WAV. Leaves everything as it was when anything goes wrong.
Future<bool> compressMeetingAudio(Meeting m) async {
  if (!isAndroid || !shouldCompress(m)) return false;
  final store = MeetingStore.instance;
  try {
    final wav = await store.audioPath(m);
    if (!await isAppWav(wav)) return false;
    final dir = (await store.dirFor(m.id)).path;
    final ext = await _channel.invokeMethod<String>('compress', {
      'path': wav,
      'outBase': '$dir/audio',
    });
    if (ext == null) return false;
    final old = m.audioFile;
    m.audioFile = 'audio.$ext';
    await store.save(m);
    if (old != m.audioFile) await File('$dir/$old').delete();
    return true;
  } catch (e) {
    debugPrint('compress skipped: $e');
    return false;
  }
}
