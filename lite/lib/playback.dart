import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'models.dart';
import 'store.dart';
import 'wav.dart';

/// Where [seconds] of a meeting falls: which part file and how far into it.
/// The parts are played one after another, so a time past the end of one
/// part is in the next.
@visibleForTesting
(int, double)? partAt(List<double> partSeconds, double seconds) {
  var from = 0.0;
  for (var i = 0; i < partSeconds.length; i++) {
    final len = partSeconds[i];
    if (seconds < from + len || i == partSeconds.length - 1) {
      return (i, math.max(0, math.min(seconds - from, len)));
    }
    from += len;
  }
  return null;
}

/// What is playing: a meeting and the time in it.
class PlayingNow {
  const PlayingNow(this.meeting, this.seconds, this.playing);
  final Meeting meeting;
  final double seconds;
  final bool playing;
}

/// One player for the whole app: tapping a line or a search result plays
/// the recording from there. Only the meeting's own files on the phone are
/// played; nothing is sent anywhere.
class LinePlayer {
  LinePlayer._();
  static final i = LinePlayer._();

  AudioPlayer? _player;
  Meeting? _meeting;
  List<String> _parts = [];
  List<double> _lengths = [];
  int _part = 0;
  StreamSubscription<Duration>? _pos;
  StreamSubscription<PlayerState>? _state;

  final now = ValueNotifier<PlayingNow?>(null);

  double get _offset => _lengths.take(_part).fold(0.0, (a, b) => a + b);

  /// Plays [m] from [seconds], a little before so the first word is heard.
  Future<void> playFrom(Meeting m, double seconds) async {
    final files = Store.i.audioParts(m);
    if (files.isEmpty) return;
    final p = _player ??= AudioPlayer();
    _meeting = m;
    _parts = [for (final f in files) f.path];
    _lengths = [for (final f in _parts) wavSeconds(f)];
    final at = partAt(_lengths, math.max(0, seconds - 0.5));
    if (at == null) return;
    await _openPart(p, at.$1, at.$2);
    _pos ??= p.positionStream.listen((d) => _publish());
    _state ??= p.playerStateStream.listen((s) async {
      if (s.processingState == ProcessingState.completed) {
        // Go on with the next part, if any.
        if (_part + 1 < _parts.length) {
          await _openPart(p, _part + 1, 0);
        } else {
          await p.pause();
          _publish();
        }
      } else {
        _publish();
      }
    });
    unawaited(p.play());
  }

  Future<void> _openPart(AudioPlayer p, int index, double seconds) async {
    _part = index;
    await p.setFilePath(_parts[index]);
    await p.seek(Duration(milliseconds: (seconds * 1000).round()));
  }

  void _publish() {
    final p = _player;
    final m = _meeting;
    if (p == null || m == null) return;
    now.value = PlayingNow(
      m,
      _offset + p.position.inMilliseconds / 1000,
      p.playing && p.processingState != ProcessingState.completed,
    );
  }

  Future<void> toggle() async {
    final p = _player;
    if (p == null) return;
    if (p.playing) {
      await p.pause();
    } else {
      await p.play();
    }
    _publish();
  }

  Future<void> stop() async {
    await _pos?.cancel();
    await _state?.cancel();
    _pos = null;
    _state = null;
    await _player?.dispose();
    _player = null;
    _meeting = null;
    now.value = null;
  }
}
