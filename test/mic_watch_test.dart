import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/mic_watch.dart';
import 'package:meetnote/services/system_audio.dart';

void main() {
  test('quiet room is not a gap', () {
    final w = SilenceWatch();
    for (var t = 0.0; t < 20; t += 0.2) {
      w.add(t, db: -85);
    }
    w.finish(20);
    expect(w.gaps, isEmpty);
    expect(w.alerting, isFalse);
  });

  test('short dropout is ignored', () {
    final w = SilenceWatch();
    w.add(0, db: -40);
    w.add(1, db: -160);
    w.add(2.5, db: -160);
    w.add(3, db: -40);
    expect(w.gaps, isEmpty);
  });

  test('call takes the microphone: alert, then a gap with its reason', () {
    final w = SilenceWatch();
    w.add(0, db: -40);
    w.add(10, db: -160);
    w.add(11, db: -160, inCall: true);
    expect(w.alerting, isFalse);
    w.add(13, db: -160, inCall: true);
    expect(w.alerting, isTrue);
    expect(w.reason, 'call');
    w.add(40, db: -35);
    expect(w.alerting, isFalse);
    expect(w.gaps, hasLength(1));
    expect(w.gaps.single.start, 10);
    expect(w.gaps.single.end, 40);
    expect(w.gaps.single.reason, 'call');
  });

  test('gap open at stop is kept; reasons reset between gaps', () {
    final w = SilenceWatch();
    w.add(0, db: -160, silenced: true);
    w.add(5, db: -30);
    w.add(6, db: -160);
    w.add(10, db: -160);
    w.finish(12);
    expect(w.gaps.map((g) => g.reason), ['silenced', 'no_signal']);
  });

  test('gaps survive a save and load', () {
    final m = Meeting(
      id: 'x',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'audio.ogg',
      micGaps: [MicGap(start: 1, end: 9, reason: 'call')],
    );
    final back = Meeting.fromJson(m.toJson());
    expect(back.micGaps.single.reason, 'call');
    expect(back.micGaps.single.end, 9);
    expect(
      Meeting.fromJson(
        (Meeting(
          id: 'y',
          title: '',
          createdAt: DateTime(2026),
          audioFile: 'a',
        ).toJson()),
      ).micGaps,
      isEmpty,
    );
  });

  test('quiet input is noticed after 10 s, and clears on sound', () {
    final w = QuietWatch();
    for (var t = 0.0; t < 9.8; t += 0.2) {
      w.add(t, db: -62);
    }
    expect(w.quiet, isFalse);
    w.add(10.2, db: -62);
    expect(w.quiet, isTrue);
    w.add(10.4, db: -20);
    expect(w.quiet, isFalse);
  });

  test('device sound silence is only judged when it is recorded', () {
    final w = QuietWatch();
    for (var t = 0.0; t < 30; t += 0.2) {
      w.add(t, db: -30);
    }
    expect(w.systemQuiet, isFalse);
    final s = QuietWatch();
    for (var t = 0.0; t < 21; t += 0.2) {
      s.add(t, db: -30, systemDb: -160);
    }
    expect(s.systemQuiet, isTrue);
    expect(s.quiet, isFalse);
    s.add(21.2, db: -30, systemDb: -25);
    expect(s.systemQuiet, isFalse);
  });

  Meeting recorded(
    String? source,
    List<MicGap> gaps, {
    List<(double, double)>? voiced,
    List<Segment>? segments,
  }) => Meeting(
    id: 'x',
    title: 't',
    createdAt: DateTime(2026),
    audioFile: 'audio.wav',
    soundSource: source,
    micGaps: gaps,
    voiced: voiced,
    segments: segments,
  );
  List<(double, double, String)> shown(Meeting m) => [
    for (final g in silentGaps(m)) (g.start, g.end, g.reason),
  ];

  test('a muted microphone loses nothing while the meeting is heard', () {
    // Muted for ten minutes; the call pauses now and then, then ends.
    final gaps = [
      MicGap(start: 1, end: 300, reason: 'no_signal'),
      MicGap(start: 300, end: 600, reason: 'no_signal'),
    ];
    final voiced = [for (var t = 0.0; t < 400; t += 10) (t, t + 6)];
    expect(shown(recorded('both', gaps, voiced: voiced)), [
      (396.0, 600.0, 'no_sound'),
    ]);
    // Without levels, the transcript shows where something was heard.
    expect(
      shown(
        recorded(
          'both',
          gaps,
          segments: [
            for (final v in voiced)
              Segment(speaker: 'A', text: 'x', start: v.$1, end: v.$2),
          ],
        ),
      ),
      [(396.0, 600.0, 'no_sound')],
    );
  });

  test('neither side heard: one gap, also across two microphone gaps', () {
    final gaps = [
      MicGap(start: 0, end: 40, reason: 'no_signal'),
      MicGap(start: 41, end: 80, reason: 'no_signal'),
    ];
    expect(shown(recorded('both', gaps, voiced: [])), [
      (0.0, 80.0, 'no_sound'),
    ]);
  });

  test('a call or another app taking the microphone is still shown', () {
    final gaps = [
      MicGap(start: 5, end: 20, reason: 'call'),
      MicGap(start: 30, end: 40, reason: 'silenced'),
    ];
    expect(shown(recorded('both', gaps, voiced: [(0, 60)])), [
      (5.0, 20.0, 'call'),
      (30.0, 40.0, 'silenced'),
    ]);
  });

  test('microphone only: every gap is shown, near ones as one', () {
    final gaps = [
      MicGap(start: 5, end: 9, reason: 'no_signal'),
      MicGap(start: 10, end: 20, reason: 'no_signal'),
      MicGap(start: 50, end: 55, reason: 'no_signal'),
    ];
    for (final source in ['mic', null]) {
      expect(shown(recorded(source, gaps, voiced: [(0, 60)])), [
        (5.0, 20.0, 'no_signal'),
        (50.0, 55.0, 'no_signal'),
      ]);
    }
  });

  test('muted in an online meeting is no reason to warn', () {
    bool muted(SoundSource s, String reason, bool quiet) =>
        mutedInMeeting(s, reason: reason, systemQuiet: quiet);
    expect(muted(SoundSource.both, 'no_signal', false), isTrue);
    expect(muted(SoundSource.both, 'no_signal', true), isFalse);
    expect(muted(SoundSource.both, 'call', false), isFalse);
    expect(muted(SoundSource.mic, 'no_signal', false), isFalse);
  });

  test('restart after a pause starts counting again', () {
    final w = QuietWatch();
    w.add(15, db: -90);
    expect(w.quiet, isTrue);
    w.restart(15);
    w.add(16, db: -90);
    expect(w.quiet, isFalse);
  });
}
