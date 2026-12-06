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
import 'people.dart';
import 'prompts.dart';
import 'stt.dart';
import 'usage.dart';
import 'verify.dart';
import 'voice_engine.dart';
import 'voice_match.dart';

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
    final total = Stopwatch()..start();
    try {
      final newTranscript = transcribe || m.segments.isEmpty;
      // Timings of the steps run now replace those of the last run.
      if (newTranscript) {
        m.timings = {};
      } else {
        m.timings.removeWhere(
          (k, _) => const {
            'summary',
            'logic',
            'timeline',
            'analysis',
            'total',
          }.contains(k),
        );
      }
      // Stop before anything is sent when a limit the user set (or the
      // free daily quota) would be passed.
      Usage.instance.check(
        free: s.isFree,
        newMeeting: newTranscript,
        requests:
            (newTranscript ? 1 : 0) +
            (transcribe && s.autoGlossary ? 1 : 0) +
            (s.splitReport ? reportParts.length : 1),
        providers: {if (newTranscript) s.effectiveStt, s.effectiveLlm},
      );
      if (newTranscript) {
        await Usage.instance.countMeeting();
        _step(id, 'upload');
        m.status = MeetingStatus.transcribing;
        m.error = null;
        await store.save(m);
        final sttClock = Stopwatch()..start();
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
                    for (final p in await PeopleStore.instance.load()) p.name,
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
        m.sttProvider = s.effectiveStt;
        m.timings['transcribe'] = sttClock.elapsedMilliseconds;
        if (m.durationSec == 0 && m.segments.isNotEmpty) {
          m.durationSec = m.segments.last.end.round();
        }
        await store.save(m);
      }
      if (m.segments.isEmpty) {
        throw Exception('no_speech');
      }
      // Voice matching runs on the phone and the term pass on the server,
      // so they run at the same time. Neither changes segment times.
      final side = <Future<void>>[
        if (transcribe && s.voiceMatch)
          _timed(m, 'voices', () async {
            await recognizeVoices(m, await store.audioPath(m));
          }),
        if (transcribe && s.autoGlossary)
          _timed(
            m,
            'terms',
            () => _learnTerms(m, Analyzer.fromSettings(s, fast: true), s),
          ),
      ];
      if (side.isNotEmpty) {
        _step(id, transcribe && s.autoGlossary ? 'terms' : 'voices');
        await Future.wait(side);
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
      final system =
          analysisSystemPrompt(
            s.outputLang,
            mode: useMode,
            meetingType: s.meetingType,
          ) +
          (s.autoGlossary ? lessonsPrompt(s.lessons) : '');
      final transcript = transcriptForPrompt(
        m,
        glossary: s.glossary,
        dictNotes: await _dictNotes(m, s),
      );
      void useTitle(Map<String, dynamic> r) {
        final title = '${r['title'] ?? ''}'.trim();
        if (title.isNotEmpty && m.title.startsWith('#')) m.title = title;
      }

      if (s.splitReport) {
        await _analyzeInParts(m, s, system, transcript, useMode, useTitle);
      } else {
        final clock = Stopwatch()..start();
        final result = await Analyzer.fromSettings(s)
            .analyze(system: system, transcript: transcript, mode: useMode);
        m.timings['analysis'] = clock.elapsedMilliseconds;
        // Check every quote and time against the transcript in code.
        m.analysis = verifyAnalysis(result, m.segments);
        useTitle(result);
      }
      m.analysisMode = useMode;
      m.analysisStale = false;
      m.llmProvider = s.effectiveLlm;
      m.timings['total'] = total.elapsedMilliseconds;
      m.status = MeetingStatus.done;
      m.error = null;
      await store.save(m);
      final secs = m.durationSec > 0
          ? m.durationSec.toDouble()
          : (m.segments.isEmpty ? 0.0 : m.segments.last.end);
      await Usage.instance.recordMeeting({
        if (newTranscript) m.sttProvider ?? s.effectiveStt,
        s.effectiveLlm,
      }, secs);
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

  /// Writes the report as [reportParts] at the same time and shows each part
  /// as soon as it arrives. A part that fails leaves the others in place and
  /// fails the run, so the user can retry.
  Future<void> _analyzeInParts(
    Meeting m,
    Settings s,
    String system,
    String transcript,
    String mode,
    void Function(Map<String, dynamic>) useTitle,
  ) async {
    final raw = <String, dynamic>{};
    final errors = <Object>[];
    Future<void> run(ReportPart part) async {
      final clock = Stopwatch()..start();
      try {
        final r = await Analyzer.fromSettings(s, fast: part.fast).analyze(
          system: system,
          transcript: transcript,
          mode: mode,
          part: part,
        );
        for (final k in part.keys) {
          raw[k] = r[k];
        }
        m.timings[part.id] = clock.elapsedMilliseconds;
        // The old report stays until the first new part replaces it.
        m.analysis = verifyAnalysis(raw, m.segments);
        useTitle(r);
        await _save(m);
        notifyListeners();
      } catch (e) {
        errors.add(e);
      }
    }

    await Future.wait([for (final p in reportParts) run(p)]);
    if (errors.isNotEmpty) throw errors.first;
  }

  /// Saves one at a time: parts finishing together would otherwise write
  /// the same file at once.
  Future<void> _saving = Future.value();
  Future<void> _save(Meeting m) {
    final next = _saving.then((_) => MeetingStore.instance.save(m));
    _saving = next.catchError((_) {});
    return next;
  }

  Future<void> _timed(
    Meeting m,
    String key,
    Future<void> Function() step,
  ) async {
    final clock = Stopwatch()..start();
    try {
      await step();
    } finally {
      m.timings[key] = clock.elapsedMilliseconds;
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

/// Names the speakers of a meeting whose voice matches a saved person.
/// Runs on the phone; skipped quietly when the voice model is not
/// downloaded or nobody has a voice sample. A name the user typed is kept.
Future<void> recognizeVoices(Meeting m, String audioPath) async {
  try {
    final engine = VoiceEngine.instance;
    final store = PeopleStore.instance;
    await store.load();
    if (!await engine.ready()) return;
    // Forget names that came from an earlier voice match.
    for (final e in m.speakerVoice.entries) {
      final p = store.byId(e.value.personId);
      if (p != null && m.speakerNames[e.key] == p.name) {
        m.speakerNames.remove(e.key);
      }
    }
    m.speakerVoice = {};
    m.speakerPrints = {};
    final labels = m.segments.map((s) => s.speaker).toSet();
    for (final label in labels) {
      final ranges = voiceRanges(m.segments, label);
      if (ranges.isEmpty) continue;
      final pcm = await engine.decodeRanges(audioPath, ranges);
      // Under 2 seconds of speech says too little about a voice.
      if (pcm.length < 32000) continue;
      m.speakerPrints[label] = await engine.embed(pcm);
    }
    final matches = matchVoices(m.speakerPrints, store.prints());
    for (final e in matches.entries) {
      final p = store.byId(e.value.$1)!;
      m.speakerVoice[e.key] = VoiceMatch(personId: p.id, score: e.value.$2);
      m.speakerNames.putIfAbsent(e.key, () => p.name);
    }
  } catch (e) {
    debugPrint('voice recognition skipped: $e');
  }
}
