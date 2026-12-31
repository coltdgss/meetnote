import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/ai_prompts.dart';
import 'package:meetnote/l10n.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/prompts.dart';

void main() {
  test('every summary template has a name in the interface', () {
    for (final k in meetingTypes) {
      expect(t('type_$k'), isNot('type_$k'), reason: k);
    }
  });

  test('stand-up template lays the summary out person by person', () {
    final p = analysisSystemPrompt('vi', meetingType: 'standup');
    expect(p, contains('person by person'));
  });

  test('custom template carries the user text, and nothing when empty', () {
    final p = analysisSystemPrompt(
      'vi',
      meetingType: 'custom',
      customTemplate: 'Chia theo Tiến độ, Rủi ro',
    );
    expect(p, contains('Chia theo Tiến độ, Rủi ro'));
    expect(meetingTypeRule('custom'), isEmpty);
    expect(
      aiPrompt(aiReportOf('custom', customTemplate: 'X1')!, 'vi'),
      contains('X1'),
    );
  });

  test('the template chosen for a meeting is saved with it', () {
    final m = Meeting(
      id: 'a',
      title: 't',
      createdAt: DateTime(2026),
      audioFile: 'a.m4a',
    )..meetingType = 'one_on_one';
    expect(Meeting.fromJson(m.toJson()).meetingType, 'one_on_one');
    m.meetingType = null;
    expect(m.toJson().containsKey('meetingType'), isFalse);
  });
}
