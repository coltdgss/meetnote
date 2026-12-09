import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/people.dart';
import 'package:meetnote/services/speaker_suggest.dart';

Meeting _m({Map<String, String>? names, Map<String, String>? guesses}) =>
    Meeting(
      id: 'x',
      title: 't',
      createdAt: DateTime(2026, 12, 9),
      audioFile: 'a',
      speakerNames: names,
      speakerGuesses: guesses,
      speakerPrints: {
        'A': [1, 0, 0],
      },
    );

Person _p(String id, String name, [List<double>? voice]) => Person(
  id: id,
  name: name,
  prints: [
    if (voice != null)
      VoicePrint(
        embedding: voice,
        source: 'meeting',
        createdAt: DateTime(2026),
      ),
  ],
);

void main() {
  final people = [
    _p('1', 'Lan'),
    _p('2', 'Tuấn', [0.95, 0.3, 0]),
    _p('3', 'Hùng', [0, 1, 0]),
  ];

  test('the closest voice comes first', () {
    final r = suggestSpeakers(m: _m(), label: 'A', people: people);
    expect(r.first.name, 'Tuấn');
    expect(r.first.voice, greaterThan(.9));
  });

  test('typing ignores accents and filters', () {
    final r = suggestSpeakers(
      m: _m(),
      label: 'A',
      people: people,
      query: 'hun',
    );
    expect(r.map((s) => s.name), ['Hùng']);
  });

  test('AI guess, invitees and frequent people rank above others', () {
    final m = _m(guesses: {'B': 'Lan'});
    final now = DateTime(2026, 12, 9);
    final uses = nameUses([
      _m(names: {'A': 'Hùng'}),
      Meeting(
        id: 'y',
        title: '',
        createdAt: DateTime(2026, 12, 1),
        audioFile: '',
        speakerNames: {'A': 'Hùng'},
      ),
    ], exceptId: 'x');
    expect(uses['hung']!.count, 1);
    final r = suggestSpeakers(
      m: m,
      label: 'B',
      people: people,
      uses: uses,
      invited: ['Minh'],
      knownNames: ['Minh'],
      now: now,
    );
    expect(r.first.name, 'Lan');
    expect(r.first.aiGuess, isTrue);
    expect(r[1].name, 'Minh');
    expect(r[1].invited, isTrue);
    expect(r[2].name, 'Hùng');
  });

  test('a name given to another speaker goes to the bottom', () {
    final r = suggestSpeakers(
      m: _m(),
      label: 'A',
      people: people,
      taken: {'Tuấn'},
    );
    expect(r.last.name, 'Tuấn');
    expect(r.last.usedHere, isTrue);
  });
}
