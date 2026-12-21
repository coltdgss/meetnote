import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/models.dart';
import 'package:meetnote/services/brief.dart';
import 'package:meetnote/services/docx.dart';
import 'package:meetnote/services/email.dart';
import 'package:meetnote/services/export.dart';
import 'package:meetnote/services/meeting_file.dart';
import 'package:meetnote/services/story.dart';
import 'package:meetnote/screens/widgets.dart';
import 'package:meetnote/services/local_speech.dart';

void main() {
  test('a missing language pack is explained with its name', () {
    final wifi = friendlyError('Exception: stt_pack_wifi|Tiếng Việt');
    expect(wifi, contains('Tiếng Việt'));
    expect(wifi, isNot(contains('stt_pack')));
    final failed = friendlyError('Exception: stt_pack_failed|Whisper base');
    expect(failed, contains('Whisper base'));
    expect(failed, isNot(equals(wifi)));
  });

  test('waiting for a pack ends when its download ends', () async {
    final packs = LocalPacks.instance;
    // Nothing downloading: returns at once.
    await packs.downloaded('none').timeout(const Duration(seconds: 1));
    packs.downloading['p'] = .5;
    var done = false;
    final wait = packs.downloaded('p').then((_) => done = true);
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    packs.downloading.remove('p');
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    packs.notifyListeners();
    await wait.timeout(const Duration(seconds: 1));
    expect(done, isTrue);
  });

  test('a meeting with only a transcript (no AI key) can be sent', () async {
    final m = Meeting(
      id: 'x',
      title: 'Họp không key',
      createdAt: DateTime(2026, 12, 21, 9),
      audioFile: 'audio.wav',
      durationSec: 30,
      segments: [
        Segment(speaker: 'A', text: 'Chào mọi người.', start: 1, end: 3),
        Segment(speaker: 'B', text: 'Bắt đầu nhé.', start: 4, end: 6),
      ],
    );
    expect(m.analysis, isNull);
    for (final text in [meetingMarkdown(m), storyMarkdown(m)]) {
      expect(text, contains('Chào mọi người.'));
      expect(text, contains('Bắt đầu nhé.'));
    }
    meetingBrief(m);
    emailBody(m);
    expect(markdownToDocx(storyMarkdown(m), title: 'x'), isNotEmpty);
    for (final f in ['docx', 'txt', 'md']) {
      expect(await meetingFileBytes(m, f, title: 'x'), isNotEmpty);
    }
  });
}
