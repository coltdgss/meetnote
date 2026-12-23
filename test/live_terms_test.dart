import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/services/live_stt.dart';
import 'package:meetnote/services/local_speech.dart';

/// The user's names and terms reach every live recogniser that takes them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GeminiLive.termsRefused = false;
    AssemblyAiLive.termsRefused = false;
  });

  Map<String, dynamic> gemini(List<String> terms) =>
      ((GeminiLive('k', language: 'vi+ja', terms: terms).config['setup']
                  as Map)['inputAudioTranscription']
              as Map)
          .cast();

  test('Gemini live gets the terms with the languages', () {
    expect(gemini(['Mễ Trì', 'PLX']), {
      'languageCodes': ['vi-VN', 'ja-JP'],
      'customVocabulary': ['Mễ Trì', 'PLX'],
    });
    expect(gemini(const []).containsKey('customVocabulary'), isFalse);
  });

  test('a session Gemini refuses with terms is tried again without', () {
    GeminiLive('k').refused();
    expect(gemini(['PLX']), contains('customVocabulary'));
    GeminiLive('k', terms: const ['PLX']).refused();
    expect(gemini(['PLX']).containsKey('customVocabulary'), isFalse);
  });

  test('AssemblyAI live gets at most 100 terms of 50 letters', () {
    final many = ['x' * 51, for (var i = 0; i < 120; i++) 'term $i'];
    final m = AssemblyAiLive('k', terms: many).termsMessage!;
    expect(m['type'], 'UpdateConfiguration');
    expect(m['keyterms_prompt'], hasLength(100));
    expect((m['keyterms_prompt'] as List).first, 'term 0');
    expect(AssemblyAiLive('k').termsMessage, isNull);
  });

  test('terms AssemblyAI answers with an error are not sent again', () {
    // Nobody waits for this connection to open, so its failure is caught.
    runZonedGuarded(() {
      AssemblyAiLive('k', terms: const ['PLX'])
        ..handle({'type': 'Begin'})
        ..handle({'error': 'Invalid keyterms_prompt'});
    }, (_, _) {});
    expect(AssemblyAiLive('k', terms: const ['PLX']).termsMessage, isNull);
  });

  test('every connection is made with the terms', () {
    List<String> of(String provider) => switch (liveConnectionFor(
      provider,
      'k',
      language: 'vi',
      terms: const ['PLX'],
    )) {
      final GeminiLive c => c.terms,
      final AssemblyAiLive c => c.terms,
      final SonioxLive c => c.terms,
      final LocalLive c => c.terms,
      _ => const [],
    };
    for (final p in liveProviders) {
      expect(of(p), ['PLX'], reason: p);
    }
  });

  test('installed packs of a mix are put together, terms included', () async {
    final root = await Directory.systemTemp.createTemp('packs');
    final before = LocalPacks.rootDir;
    final ram = LocalPacks.ramMb;
    addTearDown(() {
      LocalPacks.rootDir = before;
      LocalPacks.ramMb = ram;
      return root.delete(recursive: true);
    });
    LocalPacks.rootDir = () async => root;
    LocalPacks.ramMb = 7500;
    File('${root.path}/silero_vad.onnx').writeAsBytesSync(Uint8List(643854));
    void install(LocalModelKind kind) {
      final p = localPacks.firstWhere((p) => p.kind == kind);
      File('${root.path}/${p.id}/.ready').createSync(recursive: true);
    }

    install(LocalModelKind.dolphin);
    final alone = (await LocalPacks.instance.modelFor('vi+ja'))!;
    expect(alone.kind, LocalModelKind.dolphin);
    expect(alone.experts, isEmpty);

    install(LocalModelKind.transducer);
    install(LocalModelKind.senseVoice);
    final m = (await LocalPacks.instance.modelFor('vi+ja'))!.withTerms(['PLX']);
    final vi = m.experts[SpokenScript.latin]!;
    expect(vi.kind, LocalModelKind.transducer);
    expect(vi.language, 'vi');
    expect(vi.terms, ['PLX']);
    final pieces = const LineSplitter().convert(
      File(vi.files['pieces']!).readAsStringSync(),
    );
    expect(pieces, hasLength(2000));
    expect(m.experts[SpokenScript.eastAsian]!.language, 'ja');
  });
}
