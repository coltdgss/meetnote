import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/languages.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/prompts.dart';

void main() {
  test('report "same as meeting" uses the language chosen for the meeting', () {
    expect(reportLangFor('meeting', 'ja'), 'ja');
    expect(reportLangFor('meeting', 'ko'), 'ko');
    // Auto (or an old meeting with none) leaves it to the model.
    expect(reportLangFor('meeting', 'auto'), 'meeting');
    expect(reportLangFor('meeting', null), 'meeting');
    // An explicit report language wins over the spoken one.
    expect(reportLangFor('vi', 'ja'), 'vi');
    expect(reportLangFor('both', 'en'), 'both');
  });

  test(
    'the analysis prompt names the meeting language instead of guessing',
    () {
      final p = analysisSystemPrompt(reportLangFor('meeting', 'de'));
      expect(p, contains('German'));
      expect(p, isNot(contains('the main language spoken in the meeting')));
    },
  );

  test('the meeting keeps its own spoken language through save and load', () {
    final m = Meeting(
      id: 'x',
      title: 't',
      createdAt: DateTime(2026, 12, 16),
      audioFile: 'audio.m4a',
      meetingLang: 'es',
    );
    expect(Meeting.fromJson(m.toJson()).meetingLang, 'es');
  });

  test('languages switched while recording are kept with their times', () {
    final m = Meeting(
      id: 'x',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'audio.wav',
      meetingLang: 'vi',
      langSwitches: const [
        LangSwitch(at: 60, lang: 'ja'),
        LangSwitch(at: 120, lang: 'vi'),
      ],
    );
    expect(m.langAt(0), 'vi');
    expect(m.langAt(59.9), 'vi');
    expect(m.langAt(60), 'ja');
    expect(m.langAt(119), 'ja');
    expect(m.langAt(500), 'vi');
    // Both languages spoken: the whole file is transcribed with detection.
    expect(m.wholeLang, 'auto');
    final back = Meeting.fromJson(m.toJson());
    expect(back.langAt(90), 'ja');
    expect(back.langSwitches.length, 2);
    // Choosing one language afterwards drops the switches.
    back.setMeetingLang('ja');
    expect(back.langSwitches, isEmpty);
    expect(back.wholeLang, 'ja');
  });

  test('a meeting in one language transcribes in that language', () {
    final m = Meeting(
      id: 'x',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'audio.wav',
      meetingLang: 'ja',
    );
    expect(m.wholeLang, 'ja');
    expect(m.langAt(10), 'ja');
    expect(m.toJson().containsKey('langSwitches'), isFalse);
  });
}
