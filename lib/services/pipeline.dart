import 'dart:io';

import 'package:flutter/foundation.dart';

import '../l10n.dart';
import '../models.dart';
import '../settings.dart';
import '../storage.dart';
import 'dictionary.dart';
import 'keep_alive.dart';
import 'learning.dart';
import 'llm.dart';
import 'prompts.dart';
import 'stt.dart';
import 'verify.dart';

/// Runs transcription then analysis for a meeting and saves each step,
/// so a failure in the second step keeps the transcript.
class Pipeline extends ChangeNotifier {
  Pipeline._();
  static final Pipeline instance = Pipeline._();

  /// meeting id -> current step key (upload, transcribe, analyze).
  final Map<String, String> running = {};

  bool isRunning(String id) => running.containsKey(id);

  Future<void> process(
    String id, {
    bool transcribe = true,
    String? mode,
  }) async {
    if (isRunning(id)) return;
    final store = MeetingStore.instance;
    final m = await store.load(id);
    if (m == null) return;
    final s = Settings.instance;
    // Mark it running before any await, so a second tap cannot start it twice.
    running[id] = 'upload';
    // Keeps the app alive with a notification while the meeting is processed,
    // so the phone does not stop it when the screen goes off.
    await KeepAlive.instance.beginProcessing(
      title: t('processing_notif'),
      text: m.title.startsWith('#') ? t('processing_notif_text') : m.title,
    );
    try {
      if (transcribe || m.segments.isEmpty) {
        _step(id, 'upload');
        m.status = MeetingStatus.transcribing;
        m.error = null;
        await store.save(m);
        final stt = SpeechToText.fromSettings(s);
        final audio = File(await store.audioPath(m));
        m.segments = await stt.transcribe(
          audio,
          language: s.meetingLang,
          keyterms: sttKeyterms(
            s.glossary,
            s.autoGlossary
                ? [
                    ...s.knownPeople,
                    ...s.learnedFixes.values,
                    ...s.learnedTerms,
                  ]
                : const [],
          ),
          onProgress: (p) => _step(id, p),
        );
        m.terms = [];
        m.speakerGuesses = {};
        m.doubts = [];
        // Fixes the user taught the app in earlier meetings.
        if (s.autoGlossary) {
          m.segments = applyLearnedFixes(m.segments, s.learnedFixes).segments;
        }
        m.sttProvider = s.sttProvider;
        if (m.durationSec == 0 && m.segments.isNotEmpty) {
          m.durationSec = m.segments.last.end.round();
        }
        await store.save(m);
      }
      if (m.segments.isEmpty) {
        throw Exception('no_speech');
      }
      final analyzer = Analyzer.fromSettings(s);
      if (transcribe && s.autoGlossary) {
        _step(id, 'terms');
        await _learnTerms(m, analyzer, s);
        await store.save(m);
      }
      if (transcribe) {
        // Lines worth a second listen, after the term pass fixed what it could.
        m.doubts = await _doubts(m, s);
        await store.save(m);
      }
      _step(id, 'analyze');
      m.status = MeetingStatus.analyzing;
      await store.save(m);
      final useMode = mode ?? s.analysisMode;
      final result = await analyzer.analyze(
        system:
            analysisSystemPrompt(
              s.outputLang,
              mode: useMode,
              meetingType: s.meetingType,
            ) +
            (s.autoGlossary ? lessonsPrompt(s.lessons) : ''),
        transcript: transcriptForPrompt(
          m,
          glossary: s.glossary,
          dictNotes: await _dictNotes(m, s),
        ),
        mode: useMode,
      );
      // Check every quote and time against the transcript in code.
      m.analysis = verifyAnalysis(result, m.segments);
      m.analysisMode = useMode;
      m.llmProvider = s.llmProvider;
      final title = '${result['title'] ?? ''}'.trim();
      if (title.isNotEmpty && m.title.startsWith('#')) m.title = title;
      m.status = MeetingStatus.done;
      m.error = null;
      await store.save(m);
    } catch (e) {
      m.status = MeetingStatus.error;
      m.error = '$e';
      await store.save(m);
    } finally {
      running.remove(id);
      notifyListeners();
      await KeepAlive.instance.endProcessing();
    }
  }

  /// Finds the meeting's names and terms, fixes clear mishearings of them in
  /// the transcript and remembers them for later recordings. Optional: a
  /// failure here never stops the analysis.
  Future<void> _learnTerms(Meeting m, Analyzer analyzer, Settings s) async {
    try {
      final known = sttKeyterms(s.glossary, s.learnedTerms);
      final res = await analyzer.extractTerms(
        '${known.isEmpty ? '' : 'Known terms: ${known.join(', ')}\n'}'
        '${s.knownPeople.isEmpty ? '' : 'Known participants: ${s.knownPeople.join(', ')}\n'}'
        '${s.learnedFixes.isEmpty ? '' : 'Known mishearings (wrong -> right): ${s.learnedFixes.entries.map((e) => '${e.key} -> ${e.value}').join('; ')}\n'}'
        '${await _dictHints(m, s)}'
        '\n${transcriptForPrompt(m)}',
      );
      final fixed = applyCorrections(m.segments, res['corrections']);
      m.segments = fixed.segments;
      m.terms = [
        for (final t in (res['terms'] as List?) ?? const [])
          if ('$t'.trim().isNotEmpty) '$t'.trim(),
      ].take(60).toList();
      await s.learnTerms(m.terms);
      await s.learnMeanings(parseMeanings(res['meanings']));
      final labels = m.segments.map((x) => x.speaker).toSet();
      m.speakerGuesses = {
        for (final g in (res['speakers'] as List?) ?? const [])
          if (g is Map &&
              labels.contains('${g['label']}') &&
              '${g['name'] ?? ''}'.trim().isNotEmpty)
            '${g['label']}': '${g['name']}'.trim(),
      };
    } catch (e) {
      debugPrint('term pass skipped: $e');
    }
  }

  /// Dictionary hints for the term pass: likely mishearings of known terms,
  /// Japanese written in Latin letters, and unknown kanji words.
  Future<String> _dictHints(Meeting m, Settings s) async {
    try {
      return await Dictionary.instance.transcriptHints(
        [for (final x in m.segments) x.text],
        _knownTerms(s),
        unsure: {
          for (final (i, x) in m.segments.indexed)
            if (x.unsure.isNotEmpty) i: x.unsure,
        },
      );
    } catch (e) {
      debugPrint('dictionary hints skipped: $e');
      return '';
    }
  }

  List<String> _knownTerms(Settings s) => [
    ...sttKeyterms(s.glossary, const []),
    ...s.learnedFixes.values,
    ...s.knownPeople,
    ...s.learnedTerms,
  ];

  Future<List<Doubt>> _doubts(Meeting m, Settings s) async {
    try {
      final checks = await Dictionary.instance.checkLines([
        for (final x in m.segments) x.text,
      ], _knownTerms(s));
      return doubtsFor(m.segments, checks);
    } catch (e) {
      debugPrint('doubt check skipped: $e');
      return doubtsFor(m.segments, const []);
    }
  }

  /// Readings, Han-Viet and meanings of the meeting's terms from the
  /// offline dictionary. Optional: empty when there is no dictionary.
  Future<String> _dictNotes(Meeting m, Settings s) async {
    try {
      return await Dictionary.instance.promptNotes(
        [...m.terms, ...sttKeyterms(s.glossary, const [])],
        meanings: s.termMeanings,
        transcript: m.segments.map((x) => x.text).join('\n'),
      );
    } catch (e) {
      debugPrint('dictionary notes skipped: $e');
      return '';
    }
  }

  void _step(String id, String step) {
    running[id] = step;
    notifyListeners();
  }
}
