import 'package:flutter_test/flutter_test.dart';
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
}
