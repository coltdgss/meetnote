import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/speech_gate.dart';
import 'package:meetnote/services/stt.dart';
import 'package:meetnote/services/transcript_feedback.dart';

Segment seg(String text, double start, double end) =>
    Segment(speaker: 'A', text: text, start: start, end: end);

void main() {
  group('SpeechMap', () {
    test('joins loud readings close together, ignores quiet ones', () {
      final m = SpeechMap();
      for (var i = 0; i < 50; i++) {
        m.add(i * .2, i >= 15 && i < 25 ? -20 : -60);
      }
      m.add(5.6, -30); // 0.6 s after: same stretch
      m.add(8, -30); // a new one
      expect(m.spans.length, 2);
      expect(m.spans.first.$1, closeTo(3, 1e-9));
      expect(m.spans.first.$2, closeTo(5.8, 1e-9));
      expect(m.seconds, closeTo(2.8 + .2, 1e-9));
      expect(m.heard(0, 1), isFalse);
      expect(m.heard(1.6, 2), isTrue); // within the margin
      expect(m.heard(6.5, 7.5, pad: .2), isFalse);
    });

    test('a far voice over a quiet room counts as speech', () {
      final m = SpeechMap();
      for (var i = 0; i < 20; i++) {
        m.add(i * .2, -72); // quiet room
      }
      m.add(4, -52); // someone far from the microphone
      m.add(4.2, -72);
      expect(m.heard(4, 4.2, pad: 0), isTrue);
      // The same level over a noisy room is only noise.
      final n = SpeechMap();
      for (var i = 0; i < 20; i++) {
        n.add(i * .2, -55);
      }
      n.add(4, -52);
      expect(n.spans, isEmpty);
      // Digital silence (a muted microphone) never counts.
      final z = SpeechMap()..add(0, -160);
      expect(z.spans, isEmpty);
    });

    test('a silent recording is silent, an unknown one is not', () {
      expect(isSilent(SpeechMap()), isTrue);
      expect(isSilent(SpeechMap([(1, 1.4)])), isTrue);
      expect(isSilent(SpeechMap([(1, 3)])), isFalse);
      expect(isSilent(null), isFalse);
    });

    test('rounds to a tenth of a second', () {
      expect(SpeechMap([(1.234, 2.267)]).rounded(), [(1.2, 2.3)]);
    });
  });

  group('known inventions', () {
    test('normalize drops marks and punctuation', () {
      expect(
        normalize('Cảm ơn các bạn đã theo dõi!'),
        'cam on cac ban da theo doi',
      );
      expect(normalize('  Thanks   for watching. '), 'thanks for watching');
    });

    test('lines that are only a made-up sentence', () {
      expect(
        isKnownInvention(
          'Hãy subscribe cho kênh Ghiền Mì Gõ để không bỏ lỡ những video hấp dẫn',
        ),
        isTrue,
      );
      expect(isKnownInvention('Cảm ơn các bạn đã theo dõi.'), isTrue);
      expect(isKnownInvention('ご視聴ありがとうございました'), isTrue);
      expect(isKnownInvention('Thank you for watching!'), isTrue);
      expect(
        isKnownInvention(
          'Cảm ơn các bạn đã theo dõi báo cáo, giờ mình chuyển sang phần ngân sách quý sau',
        ),
        isFalse,
      );
      expect(isKnownInvention('xin chào mọi người'), isFalse);
      expect(isKnownInvention(''), isFalse);
    });
  });

  group('dropInvented', () {
    test('drops lines in silence and made-up sentences', () {
      final speech = SpeechMap([(10, 20)]);
      final r = dropInvented([
        seg('alo alo một hai ba bốn', 0, 3),
        seg('bắt đầu họp nhé', 11, 14),
        seg('Thanks for watching', 15, 16),
        seg('tôi đang thử micro', 40, 42),
      ], speech);
      expect(r.kept.map((s) => s.text), ['bắt đầu họp nhé']);
      expect(r.dropped.length, 3);
    });

    test('unknown levels keep everything but made-up sentences', () {
      final r = dropInvented([
        seg('alo alo', 0, 3),
        seg('Cảm ơn các bạn đã theo dõi', 5, 6),
      ], null);
      expect(r.kept.map((s) => s.text), ['alo alo']);
    });

    test('drifted times in a long recording are not trusted', () {
      // 60 s of speech but most lines fall outside it: the times are off,
      // so nothing is dropped for silence.
      final speech = SpeechMap([(0, 60)]);
      final lines = [
        for (var i = 0; i < 10; i++)
          seg('câu $i', 100.0 + i * 10, 105.0 + i * 10),
      ];
      expect(dropInvented(lines, speech).kept.length, 10);
    });
  });

  group('Meeting.voiced', () {
    test('is kept in JSON, null when unknown', () {
      final m = Meeting(
        id: 'x',
        title: 't',
        createdAt: DateTime(2026),
        audioFile: 'a.wav',
        voiced: [(1, 2.5)],
      );
      final back = Meeting.fromJson(m.toJson());
      expect(back.voiced, [(1.0, 2.5)]);
      final none = Meeting.fromJson(
        Meeting(
          id: 'y',
          title: 't',
          createdAt: DateTime(2026),
          audioFile: 'a.wav',
        ).toJson(),
      );
      expect(none.voiced, isNull);
      final silent = Meeting.fromJson(
        Meeting(
          id: 'z',
          title: 't',
          createdAt: DateTime(2026),
          audioFile: 'a.wav',
          voiced: [],
        ).toJson(),
      );
      expect(silent.voiced, isEmpty);
    });
  });

  group('audioFacts', () {
    test('lists lines in silence by number and time, no words', () {
      final m = Meeting(
        id: 'x',
        title: 't',
        createdAt: DateTime(2026),
        audioFile: 'a.wav',
        durationSec: 60,
        voiced: [(10, 20)],
        segments: [seg('bí mật', 12, 14), seg('alo alo', 40, 42)],
      );
      final f = audioFacts(m);
      expect(f, contains('lines in silence: 1 (#2 0:40)'));
      expect(f, isNot(contains('bí mật')));
      expect(f, isNot(contains('alo')));
    });
  });

  group('Gemini prompt', () {
    test('asks for nothing when nobody speaks', () {
      final p = geminiSttPrompt('vi', const []);
      expect(p, contains('If nobody speaks, return {"segments":[]}'));
      expect(p, contains('Never guess, complete or invent words'));
    });
  });
}
