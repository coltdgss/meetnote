import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/readiness.dart';

List<String> _ids(ReadyState s) => [for (final t in readyTips(s)) t.id];

void main() {
  test('offline without the pack: download it, with the stand-in named', () {
    final tips = readyTips(
      const ReadyState(
        liveStt: 'local',
        isFree: true,
        langs: ['vi'],
        llmChain: ['gemini'],
        cloudLive: 'gemini',
      ),
    );
    expect(tips, hasLength(1));
    expect(tips.first.action, TipAction.downloadPack);
    expect(tips.first.pack, isNotNull);
  });

  test('pack tips follow download, error and space', () {
    const base = ReadyState(
      liveStt: 'local',
      isFree: true,
      langs: ['vi'],
      llmChain: ['gemini'],
    );
    final pack = readyTips(base).first.pack!;
    ReadyState with_({
      Map<String, double> dl = const {},
      Map<String, String> err = const {},
      int? free,
    }) => ReadyState(
      liveStt: 'local',
      isFree: true,
      langs: const ['vi'],
      llmChain: const ['gemini'],
      downloading: dl,
      packErrors: err,
      freeBytes: free,
    );
    expect(_ids(with_(dl: {pack.id: .4})), ['pack_dl_${pack.id}']);
    expect(_ids(with_(err: {pack.id: 'x'})), ['pack_err_${pack.id}']);
    expect(_ids(with_(free: 1000)), ['pack_space_${pack.id}']);
    expect(readyTips(with_(free: 1000)).first.action, TipAction.openStorage);
    // Installed: nothing to say.
    expect(
      readyTips(
        ReadyState(
          liveStt: 'local',
          isFree: true,
          langs: const ['vi'],
          installed: {pack.id},
          llmChain: const ['gemini'],
        ),
      ),
      isEmpty,
    );
  });

  test('AI mode offline: switch to on device when a pack is there', () {
    const lang = ['vi'];
    final pack = readyTips(
      const ReadyState(liveStt: 'local', isFree: true, langs: lang),
    ).first.pack!;
    final withPack = readyTips(
      ReadyState(
        liveStt: 'gemini',
        isFree: false,
        langs: lang,
        installed: {pack.id},
        online: false,
        llmChain: const ['gemini'],
        cloudLive: 'gemini',
      ),
    );
    expect(withPack.first.id, 'net_ai');
    expect(withPack.first.action, TipAction.useOffline);
    final noPack = readyTips(
      const ReadyState(
        liveStt: 'gemini',
        isFree: false,
        langs: lang,
        online: false,
        llmChain: ['gemini'],
        cloudLive: 'gemini',
      ),
    );
    expect(noPack.first.action, TipAction.openPacks);
  });

  test('keys, limits and a failing AI each get a tip to AI settings', () {
    expect(
      _ids(
        const ReadyState(
          liveStt: 'soniox',
          isFree: false,
          langs: ['vi'],
          sttKey: false,
        ),
      ),
      ['live_key', 'stt_key', 'ai_key'],
    );
    expect(
      _ids(
        const ReadyState(
          liveStt: 'off',
          isFree: true,
          langs: ['vi'],
          llmChain: ['gemini'],
          freeLeft: 0,
        ),
      ),
      ['free_out'],
    );
    final tips = readyTips(
      const ReadyState(
        liveStt: 'off',
        isFree: false,
        langs: ['vi'],
        llmChain: ['claude', 'gemini'],
        budget: 5,
        spent: 6,
        creditOut: ['claude'],
        chosenLlm: 'claude',
        failing: {'claude'},
      ),
    );
    expect(
      [for (final t in tips) t.id],
      ['budget_out', 'credit_claude', 'ai_fail_claude'],
    );
    expect(tips.every((t) => t.action == TipAction.openAi), isTrue);
    expect(tips.last.body, contains('Gemini'));
  });

  test('no network in offline mode is only information', () {
    final tips = readyTips(
      const ReadyState(
        liveStt: 'local',
        isFree: true,
        langs: [],
        online: false,
        llmChain: ['gemini'],
      ),
    );
    expect(tips.single.id, 'net_off');
    expect(tips.single.warn, isFalse);
  });
}
