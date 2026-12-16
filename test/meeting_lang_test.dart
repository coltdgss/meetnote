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
}
