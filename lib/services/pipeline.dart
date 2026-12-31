import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:flutter/foundation.dart';

import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../screens/ready_tips.dart' show prefetchPackFor;
import 'app_log.dart';
import '../screens/error_note.dart' show errorKind, friendlyError;
import '../screens/translate_ui.dart'
    show translateOther, translateReader, translateSpoken;
import 'audio_clip.dart';
import 'auto_name.dart';
import 'calendar.dart';
import 'channel_split.dart';
import '../edition.dart';
import '../projects.dart';
import '../settings.dart';
import 'account.dart';
import 'ai_translator.dart';
import 'managed_listen.dart';
import '../storage.dart';
import 'compress.dart';
import 'condense.dart';
import 'dictionary.dart';
import 'exec_report.dart';
import 'keep_alive.dart';
import 'http_util.dart';
import 'live_stt.dart';
import 'live_translate.dart';
import 'improve.dart';
import 'local_speech.dart';
import 'lang_guard.dart';
import 'learning.dart';
import 'llm.dart';
import 'notify.dart';
import 'people.dart';
import 'follow_up.dart';
import 'project_memory.dart';
import 'prompts.dart';
import 'rolling.dart';
import 'second_language.dart';
import 'speaker_turns.dart';
import 'speech_gate.dart';
import 'stt.dart';
import 'translate.dart';
import 'term_pairs.dart';
import 'translator.dart';
import 'usage.dart';
import 'verify.dart';
import 'voice_engine.dart';
import 'voice_match.dart';
import 'wav_writer.dart';

/// How a run ended, for the in-app toast.
class PipelineResult {
  const PipelineResult({
    required this.id,
    required this.title,
    this.error,
    this.retrying = false,
  });
  final String id;
  final String title;

  /// Why it failed, in plain words; null when the report is ready.
  final String? error;

  /// It failed for lack of connection and runs again once back online.
  final bool retrying;

  bool get ok => error == null;
}

/// Runs transcription then analysis for a meeting and saves each step,
/// so a failure in the second step keeps the transcript.
class Pipeline extends ChangeNotifier {
  Pipeline._();
  static final Pipeline instance = Pipeline._();

  /// meeting id -> current step key (upload, transcribe, analyze).
  final Map<String, String> running = {};

  bool isRunning(String id) => running.containsKey(id);

  /// Meetings whose report was finished while the app ran and that have not
  /// been opened since: marked "new" in the list.
  final Set<String> unseen = {};

  void markSeen(String id) {
    if (unseen.remove(id)) notifyListeners();
  }

  final _finished = StreamController<PipelineResult>.broadcast();

  /// One event each time a run ends, done or failed: the app tells the user
  /// in a toast, wherever they are in it.
  Stream<PipelineResult> get finished => _finished.stream;

  /// Stop was pressed: the recording is being closed and saved. Shown as
  /// running at once, so the meeting never looks idle before [process].
  void beginSaving(String id) {
    running[id] = 'saving';
    notifyListeners();
  }

  /// Saved, and not processed now (auto-processing is off, or saving failed).
  void endSaving(String id) {
    if (running[id] != 'saving') return;
    running.remove(id);
    notifyListeners();
  }

  Future<void> process(
    String id, {
    bool transcribe = true,
    String? mode,
  }) async {
    // A meeting just stopped is still marked 'saving': processing takes over.
    if (isRunning(id) && running[id] != 'saving') return;
    // Mark it running before any await, so a second tap cannot start it twice.
    running[id] = 'upload';
    final store = MeetingStore.instance;
    final Meeting? found;
    try {
      found = await store.load(id);
    } catch (_) {
      running.remove(id);
      notifyListeners();
      rethrow;
    }
    if (found == null) {
      running.remove(id);
      notifyListeners();
      return;
    }
    final m = found;
    final s = Settings.instance;
    // From now on the meeting screen edits this same object.
    store.hold(m);
    notifyListeners();
    // Keeps the app alive with a notification while the meeting is processed,
    // so the phone does not stop it when the screen goes off.
    await KeepAlive.instance.beginProcessing(
      title: t('processing_notif'),
      text: shownTitle(m).isEmpty ? t('processing_notif_text') : shownTitle(m),
    );
    final total = Stopwatch()..start();
    try {
      // Transcribed live while recording: only the parts it missed are
      // sent again, and the speakers are told apart on the phone.
      final useLive = m.livePending && m.liveStt != null;
      final newTranscript = useLive || transcribe || m.segments.isEmpty;
      final needsStt = !useLive || m.liveGaps.isNotEmpty || m.segments.isEmpty;
      final fresh = transcribe || useLive;
      // Kept until there is a new transcript, so a retry after a failure
      // transcribes too instead of reporting on the old lines.
      if (newTranscript && !useLive) m.transcriptPending = true;
      // Without a key for any AI the full transcript is the result: the
      // report (and the AI term pass) wait until a key is entered.
      var hasAi = s.llmChain.isNotEmpty;
      // Commercial edition with no AI minutes left: the same, the report
      // waits until there are some. A meeting that has a report was
      // counted already and can always be analysed again.
      if (hasAi && isPlayEdition && m.analysis == null) {
        await Account.instance.refreshIfOld();
        if (Account.instance.outOfMinutes) {
          if (!newTranscript && m.status != MeetingStatus.error) {
            throw UsageLimitException(
              Account.instance.isSubscribed ? planLimitCode : proNeededCode,
            );
          }
          hasAi = false;
        }
      }
      // Asked for a report again with no key: say what is missing. A run
      // that failed before is simply finished with its transcript.
      if (!hasAi && !newTranscript && m.status != MeetingStatus.error) {
        throw Exception('missing_llm_key');
      }
      // Made on the device: nothing is sent, so no online limit applies.
      final sttLocal =
          newTranscript && needsStt && await _transcribesLocally(m, s);
      // A job the provider is still working on from a run that was cut off
      // (app closed): wait for it rather than upload and pay again.
      // Not one made in another language than the meeting has now.
      final sttLang = m.wholeLang ?? s.meetingLang;
      final job = m.sttJob;
      final resumeJob =
          !useLive &&
              newTranscript &&
              job?['provider'] == s.effectiveStt &&
              (job?['lang'] ?? sttLang) == sttLang
          ? job!['id']
          : null;
      if (resumeJob == null) m.sttJob = null;
      // The calendar event it was recorded in gives the name and the
      // people, once, before anything else uses them.
      if (fresh && s.calendarLink && m.calendarEvent == null) {
        try {
          if (!await CalendarService.instance
              .autoLink(m)
              .timeout(const Duration(seconds: 20))) {
            m.calendarEvent = '';
          }
          await store.save(m);
        } catch (e) {
          debugPrint('calendar link failed: $e');
        }
      }
      // What earlier meetings of the same project tell about this one.
      final memory = await memoryFor(m);
      final follow = memory.toFollow;
      _titles[id] = shownTitle(m);
      _plans[id] = [
        if (newTranscript && needsStt) 'transcribe',
        if (fresh &&
            (s.voiceMatch || (useLive && !liveHasSpeakers(m.liveStt!))))
          'voices',
        if (fresh && s.autoGlossary && hasAi) 'terms',
        if (hasAi) 'analyze',
      ];
      // Timings of the steps run now replace those of the last run.
      if (newTranscript) {
        m.timings = {};
      } else {
        m.timings.removeWhere(
          (k, _) => const {
            'overview',
            'summary',
            'details',
            'logic',
            'timeline',
            'follow_up',
            'synthesis',
            'exec',
            'analysis',
            'total',
          }.contains(k),
        );
      }
      // Nothing loud enough to be speech was recorded: no recogniser is
      // asked (and paid), since it could only make words up.
      final speech = m.voiced == null ? null : SpeechMap(List.of(m.voiced!));
      if (newTranscript && isSilent(speech)) {
        m.segments = [];
        throw Exception('no_speech');
      }
      // Stop before anything is sent when a limit the user set (or the
      // free daily quota) would be passed.
      void check({required bool ai}) => Usage.instance.check(
        free: s.isFree,
        newMeeting: newTranscript && resumeJob == null,
        requests:
            (newTranscript && needsStt && !sttLocal
                ? (s.effectiveStt == 'gemini'
                      ? geminiWindows(m.durationSec.toDouble()).length
                      : 1)
                : 0) +
            (ai && fresh && s.autoGlossary ? 1 : 0) +
            (ai ? (s.splitReport ? reportParts.length + 2 : 1) : 0) +
            (ai && follow.isNotEmpty ? 1 : 0),
        providers: {
          if (newTranscript && needsStt && !sttLocal) s.effectiveStt,
          if (ai) s.effectiveLlm,
        },
      );
      // A transcript that costs nothing (made on the device, or finished
      // while recording) is completed all the same: only the report waits.
      UsageLimitException? aiLimit;
      try {
        check(ai: hasAi);
      } on UsageLimitException catch (e) {
        if (!hasAi ||
            !newTranscript ||
            (needsStt && !sttLocal) ||
            e.code == 'limit_meetings_day') {
          rethrow;
        }
        aiLimit = e;
        hasAi = false;
        _plans[id]!.removeWhere((x) => x == 'terms' || x == 'analyze');
      }
      if (newTranscript) {
        if (resumeJob == null) await Usage.instance.countMeeting();
        _step(id, sttLocal ? 'transcribe' : 'upload');
        m.status = MeetingStatus.transcribing;
        m.error = null;
        await store.save(m);
        final sttClock = Stopwatch()..start();
        final keyterms = hearingTerms(
          s,
          m,
          memory,
          savedPeople: [
            if (s.autoGlossary)
              for (final p in await PeopleStore.instance.load()) p.name,
          ],
        );
        final audio = File(await store.audioPath(m));
        if (useLive) {
          m.segments = await _finishLive(m, audio, s, keyterms);
        } else {
          final stt = await _sttFor(m, s);
          m.deviceSpans = [];
          m.segments = await stt.transcribe(
            audio,
            language: sttLang,
            keyterms: keyterms,
            onProgress: (p) => _step(id, p),
            resumeJob: resumeJob,
            durationSec: m.durationSec.toDouble(),
            onJob: (job) {
              m.sttJob = job == null
                  ? null
                  : {'provider': s.effectiveStt, 'id': job, 'lang': sttLang};
              _save(m);
            },
          );
          // The job's own saves finish before the next one starts.
          await _saving;
          m.sttJob = null;
          m.sttProvider = stt is LocalStt ? 'local' : s.effectiveStt;
          // On-device lines have one speaker: voices are told apart here.
          if (stt is LocalStt) {
            _step(id, 'voices');
            m.segments = await _apart(m, _unknown(m.segments), audio, sttLang);
          }
        }
        // Unclear speech written in a language nobody chose.
        m.segments = keepSpokenLines(m.segments, sttLang);
        // Mic and device sound recorded together: who spoke at the
        // microphone ("me") and who in the call, from how loud each side
        // was, whatever the recogniser's own labels said.
        m.speakerSide = {};
        final sides = await _bySide(m);
        if (sides != null) {
          m.segments = sides.segments;
          m.speakerSide = sides.sides;
        }
        // Lines a recogniser made up from silence or noise.
        final gate = dropInvented(m.segments, speech);
        if (gate.dropped.isNotEmpty) {
          debugPrint(
            'pipeline: dropped ${gate.dropped.length} lines heard in silence',
          );
          m.segments = gate.kept;
        }
        m.transcriptPending = false;
        _transcriptRuns[id] = transcriptRun(id) + 1;
        m.terms = [];
        m.speakerGuesses = {};
        m.doubts = [];
        m.toConfirm = true;
        m.otherLangDismissed = false;
        // Fixes the user taught the app in earlier meetings.
        if (s.autoGlossary && !_fixed.remove(id)) {
          m.segments = applyLearnedFixes(
            m.segments,
            fixesFor(s, m.wholeLang ?? s.meetingLang),
          ).segments;
        }
        m.timings['transcribe'] = sttClock.elapsedMilliseconds;
        if (m.durationSec == 0 && m.segments.isNotEmpty) {
          m.durationSec = m.segments.last.end.round();
        }
        // A name from what was said, until the report brings a better one.
        nameFromTranscript(m);
        _titles[id] = shownTitle(m);
        await store.save(m);
      }
      if (m.segments.isEmpty) {
        throw Exception('no_speech');
      }
      // Voice matching runs on the phone and the term pass on the server,
      // so they run at the same time. Neither changes segment times.
      final side = <Future<void>>[
        if (fresh && s.voiceMatch)
          _timed(m, 'voices', () async {
            await recognizeVoices(m, await store.audioPath(m));
          }),
        if (fresh && s.autoGlossary && hasAi)
          _timed(
            m,
            'terms',
            () => _learnTerms(
              m,
              Analyzer.fromSettings(s, fast: true, meeting: m, part: 'terms'),
              s,
              memory.terms,
            ),
          ),
      ];
      if (side.isNotEmpty) {
        _step(id, fresh && s.autoGlossary && hasAi ? 'terms' : 'voices');
        await Future.wait(side);
        await store.save(m);
      }
      if (fresh) {
        // Lines worth a second listen, after the term pass fixed what it could.
        m.doubts = await _doubts(m, s);
        await store.save(m);
      }
      if (aiLimit != null) {
        // A retry only makes the report, so live use is counted now.
        if (useLive) {
          await Usage.instance.recordLive(
            m.liveStt!,
            onlineSec(m, m.durationSec.toDouble()),
            livePerHour(m.liveStt!, translated: m.translatedLive),
          );
        }
        throw aiLimit;
      }
      // Which AIs wrote the report, and which failed and were skipped.
      final llmUsed = <String>{};
      final llmSkipped = <String>{};
      if (hasAi) {
        _step(id, 'analyze');
        m.status = MeetingStatus.analyzing;
        await store.save(m);
        final useMode = mode ?? s.analysisMode;
        final system =
            analysisSystemPrompt(
              writeLangFor(m, s),
              durationSec: m.durationSec,
              mode: useMode,
              meetingType: m.meetingType ?? s.meetingType,
              customTemplate: s.customTemplate,
            ) +
            s.myContext.reportRule() +
            (s.autoGlossary ? lessonsPrompt(s.lessons) : '');
        final dictNotes = await _dictNotes(m, s);
        var transcript = transcriptForPrompt(
          m,
          glossary: s.contextText,
          dictNotes: dictNotes,
          earlier: memory.promptNote(),
          people: await _peopleNote(m),
        );
        final ticks = m.analysis?['action_items'];
        final followed = m.analysis?['follow_up'];
        // The final report reads the whole transcript in one request. Only
        // when it is longer than the model can take is it replaced by notes
        // taken part by part (each part read with the notes before it).
        final limit = contextLimit(s.llmChain);
        if (transcript.length > limit) {
          _step(id, 'condense');
          final at = transcript.indexOf('Meeting recorded ');
          final header = at > 0 ? transcript.substring(0, at) : '';
          transcript = await condenseTranscript(
            m,
            Analyzer.fromSettings(s, fast: true, meeting: m),
            limit: limit,
            header: header,
          );
          _step(id, 'analyze');
        }
        // The director's report. On the paid plan it is written at the same
        // time as the other parts, so it adds no waiting, but after the
        // first: that one puts the transcript in Claude's cache. The free
        // plan has few requests a day: there it is written when the user
        // asks for it, and from then on again with the rest.
        final execBefore = m.analysis?['exec'];
        // What stays of a bilingual report is not translated again.
        final inBoth = reportLangs('${m.analysis?['report_lang']}').length > 1
            ? textsOf(_previousReport(m))
            : <String>{};
        Future<Map<String, dynamic>?>? exec;
        void startExec() => exec ??= _execReport(
          m,
          s,
          transcript,
          mode: useMode,
          reportSystem: _sharesTranscript(s) ? system : null,
        );

        // Two models share the report, when the server says so.
        final plan = isPlayEdition ? Account.instance.state : null;
        // Plus has the short report: the summary and the customer's side.
        final short = plan != null && plan.subscribed && !plan.premium;
        final mixed = short || (plan?.reportMix ?? false);

        void useTitle(Map<String, dynamic> r) {
          final title = '${r['title'] ?? ''}'.trim();
          if (title.isNotEmpty && m.title.startsWith('#')) m.title = title;
        }

        if (mixed) {
          await _analyzeMixed(
            m,
            s,
            system,
            transcript,
            useMode,
            useTitle,
            llmUsed,
            llmSkipped,
            short: short,
          );
        } else if (s.splitReport) {
          await _analyzeInParts(
            m,
            s,
            system,
            transcript,
            useMode,
            useTitle,
            llmUsed,
            llmSkipped,
            onOverview: () {
              if (!s.isFree) startExec();
            },
          );
        } else {
          if (!s.isFree) startExec();
          final clock = Stopwatch()..start();
          final ai = Analyzer.fromSettings(s, meeting: m);
          final result = await ai.analyze(
            system: system,
            transcript: transcript,
            mode: useMode,
          );
          llmUsed.add(ai.used!);
          llmSkipped.addAll(ai.failed.keys);
          m.timings['analysis'] = clock.elapsedMilliseconds;
          if (result.remove(shortenedKey) == true) {
            result['shortened'] = ['analysis'];
          }
          // Check every quote and time against the transcript in code.
          m.analysis = verifyAnalysis(result, m.segments);
          m.analysis!['report_lang'] = writeLangFor(m, s);
          _reportRuns[m.id] = reportRun(m.id) + 1;
          useTitle(result);
        }
        keepTicks(ticks, m);
        await _followUp(m, s, system, transcript, useMode, follow, followed);
        if (mixed) {
          // Saved as soon as it was there.
        } else {
          if (execBefore != null) startExec();
          if (await exec ?? execBefore case final x? when m.analysis != null) {
            m.analysis = verifyAnalysis({
              ...m.analysis!,
              'exec': x,
            }, m.segments);
          }
        }
        if (translatedPair(m, s) != null && m.analysis != null) {
          _step(id, 'translate');
          final both = await addSecondLanguage(
            m,
            s,
            _previousReport(m),
            keep: inBoth,
          );
          // Without it the report stays, in one language.
          if (both != null) {
            m.analysis = verifyAnalysis(both, m.segments);
            m.analysis!['report_lang'] = reportLangFor(
              m.outputLang ?? s.outputLang,
              m.meetingLang,
            );
          }
        }
        m.analysisMode = useMode;
        m.analysisStale = false;
        m.llmProvider = llmUsed.firstOrNull ?? s.effectiveLlm;
        m.llmSkipped = llmSkipped.difference(llmUsed).toList();
      }
      m.timings['total'] = total.elapsedMilliseconds;
      m.status = MeetingStatus.done;
      m.error = null;
      m.transcriptPending = false;
      await store.save(m);
      final secs = m.durationSec > 0
          ? m.durationSec.toDouble()
          : (m.segments.isEmpty ? 0.0 : m.segments.last.end);
      await Usage.instance.recordMeeting({
        if (newTranscript) m.sttProvider ?? s.effectiveStt,
        if (hasAi) ...llmUsed.isEmpty ? {s.effectiveLlm} : llmUsed,
      }, secs);
      if (useLive && m.liveStt != null) {
        await Usage.instance.recordLive(
          m.liveStt!,
          onlineSec(m, secs),
          livePerHour(m.liveStt!, translated: m.translatedLive),
        );
      }
      _autoRetries.remove(id);
      // The raw sound kept for live transcription is not needed any more:
      // about a tenth of the size as Opus.
      if (shouldCompress(m)) {
        _step(id, 'compress');
        await compressMeetingAudio(m);
      }
      unseen.add(id);
      _finished.add(PipelineResult(id: id, title: shownTitle(m)));
      if (!Notify.appVisible) {
        await Notify.show(
          meetingId: id,
          title: t('notif_done_title'),
          text: shownTitle(m).isEmpty ? t('notif_done_text') : shownTitle(m),
          shareLabel: t('share'),
        );
      }
    } catch (e) {
      m.status = MeetingStatus.error;
      // Kept with the meeting (and synced): never a key or a signed link.
      m.error = redactSecrets('$e');
      debugPrint('processing failed: $e');
      // The failure may be this very save (a file Windows keeps locked):
      // the user is still told, and the list offers to try again.
      try {
        await store.save(m);
      } catch (_) {}
      final network = errorKind('$e') == 'network';
      // Lost connection: try again by itself once the phone is back online.
      final retry = network && (_autoRetries[id] ?? 0) < 3;
      if (retry) _retryWhenOnline(id);
      _finished.add(
        PipelineResult(
          id: id,
          title: shownTitle(m),
          error: friendlyError('$e'),
          retrying: retry,
        ),
      );
      if (!Notify.appVisible || retry) {
        final why = friendlyError('$e');
        await Notify.show(
          meetingId: id,
          title: t('notif_error_title'),
          text: [
            if (shownTitle(m).isNotEmpty) shownTitle(m),
            why,
            retry ? t('notif_retry_online') : t('notif_tap_retry'),
          ].join('\n'),
        );
      }
    } finally {
      store.release(id);
      _plans.remove(id);
      _titles.remove(id);
      _fixed.remove(id);
      running.remove(id);
      notifyListeners();
      await KeepAlive.instance.endProcessing();
    }
  }

  /// Writes the report in parts and shows each part as soon as it arrives:
  /// first the big picture (the anchor every part is told), then
  /// [reportParts] (at the same time, or one by one on the free plan to stay
  /// inside its per-minute limits), then a last pass that reads all parts
  /// and rewrites the summary as one connected story. A part that fails
  /// keeps that part of the previous report and fails the run, so the user
  /// can retry.
  Future<void> _analyzeInParts(
    Meeting m,
    Settings s,
    String system,
    String transcript,
    String mode,
    void Function(Map<String, dynamic>) useTitle,
    Set<String> used,
    Set<String> skipped, {
    required void Function() onOverview,
  }) async {
    // The previous report stays, part by part, until each new part
    // replaces it: a failed part no longer empties the report.
    final raw = _previousReport(m);
    final shortened = <String>{};
    final errors = <Object>[];
    String? context;
    Future<bool> run(ReportPart part) async {
      final clock = Stopwatch()..start();
      try {
        final ai = Analyzer.fromSettings(
          s,
          fast: part.fast,
          ofReport: true,
          meeting: m,
          part: part.id,
        );
        final r = await ai.analyze(
          system: system,
          transcript: transcript,
          mode: mode,
          part: part,
          context: part == synthesisPart ? synthesisContext(raw) : context,
        );
        used.add(ai.used!);
        skipped.addAll(ai.failed.keys);
        if (r.remove(shortenedKey) == true) {
          shortened.add(part.id);
        } else {
          shortened.remove(part.id);
        }
        for (final k in part.keys) {
          raw[k] = r[k];
        }
        if (shortened.isNotEmpty) raw['shortened'] = shortened.toList();
        m.timings[part.id] = clock.elapsedMilliseconds;
        useTitle(r);
        await _showReport(m, s, raw);
        return true;
      } catch (e) {
        errors.add(e);
        return false;
      }
    }

    _step(m.id, 'overview');
    await run(overviewPart);
    onOverview();
    if (raw['overview'] is Map) context = overviewContext(raw['overview']);
    errors.clear();
    _step(m.id, 'analyze');
    if (s.isFree) {
      for (final p in reportParts) {
        await run(p);
      }
    } else {
      await Future.wait([for (final p in reportParts) run(p)]);
    }
    if (errors.isNotEmpty) throw errors.first;
    // The last pass ties the parts together. Without it the summary the
    // summary part wrote stays, so a failure here does not fail the run.
    _step(m.id, 'synthesis');
    if (!await run(synthesisPart)) {
      debugPrint('synthesis failed: ${errors.last}');
      errors.clear();
    }
  }

  /// The report [m] has now, without what is worked out from it.
  Map<String, dynamic> _previousReport(Meeting m) =>
      <String, dynamic>{...?m.analysis}
        ..remove('verification')
        ..remove('summary_unseen')
        ..remove('shortened');

  /// Checks and saves the report as far as it is written, and shows it.
  Future<void> _showReport(
    Meeting m,
    Settings s,
    Map<String, dynamic> raw,
  ) async {
    m.analysis = verifyAnalysis(raw, m.segments);
    m.analysis!['report_lang'] = writeLangFor(m, s);
    _reportRuns[m.id] = reportRun(m.id) + 1;
    await _save(m);
    notifyListeners();
  }

  /// How long the summary waits for the director's report to begin.
  static const _cacheWait = Duration(seconds: 30);

  /// Writes the report with two models at once: the main one the director's
  /// report, which is shown as soon as it is there, and the summary; the
  /// fast one the rest. A part of the fast model with a quote or a number
  /// that is not in the transcript is written once more by the main model,
  /// and the version with fewer faults is kept.
  /// [short]: only the summary and the customer's side, all with the model
  /// the server has for that plan.
  Future<void> _analyzeMixed(
    Meeting m,
    Settings s,
    String system,
    String transcript,
    String mode,
    void Function(Map<String, dynamic>) useTitle,
    Set<String> used,
    Set<String> skipped, {
    bool short = false,
  }) async {
    final raw = _previousReport(m);
    final shortened = <String>{};
    final errors = <Object>[];
    final notes = notesContext(m);

    Future<Map<String, dynamic>> ask(
      ReportPart part, {
      bool redo = false,
    }) async {
      final ai = Analyzer.fromSettings(
        s,
        fast: part.fast && !redo,
        ofReport: true,
        meeting: m,
        part: part.id,
        redo: redo,
      );
      final r = await ai.analyze(
        system: system,
        transcript: transcript,
        mode: mode,
        part: part,
        context: [
          if (part == mixedSummary) mixedSummaryNote,
          ?notes,
        ].join('\n\n'),
      );
      used.add(ai.used!);
      skipped.addAll(ai.failed.keys);
      return r;
    }

    int faults(Map<String, dynamic> r) {
      final f = partFaults(r, m.segments);
      return f.quotes + f.numbers.length;
    }

    /// The fast model's version, or the main model's where that is better.
    Future<Map<String, dynamic>> checked(ReportPart part) async {
      Map<String, dynamic>? first;
      try {
        first = await ask(part);
        if (faults(first) == 0) return first;
      } catch (e) {
        // No line or no minutes: the main model would fail the same way.
        if (isOffline(e) || e is UsageLimitException) rethrow;
        debugPrint('${part.id}: the fast model failed: $e');
      }
      try {
        final again = await ask(part, redo: true);
        if (first == null || faults(again) <= faults(first)) return again;
      } catch (e) {
        if (first == null) rethrow;
        debugPrint('${part.id} not written again: $e');
      }
      return first;
    }

    Future<void> run(ReportPart part) async {
      final clock = Stopwatch()..start();
      try {
        final r = await (part.fast ? checked(part) : ask(part));
        if (r.remove(shortenedKey) == true) shortened.add(part.id);
        for (final k in part.keys) {
          raw[k] = r[k];
        }
        if (shortened.isNotEmpty) raw['shortened'] = shortened.toList();
        m.timings[part.id] = clock.elapsedMilliseconds;
        useTitle(r);
        await _showReport(m, s, raw);
      } catch (e) {
        errors.add(e);
      }
    }

    // The summary reads the transcript from the cache the director's report
    // fills, which works once that answer has begun.
    final begun = Completer<void>();
    void begin() {
      if (!begun.isCompleted) begun.complete();
    }

    Future<void> director() async {
      final x = await _execReport(
        m,
        s,
        transcript,
        reportSystem: system,
        // The same effort as the summary: another one misses the cache.
        mode: mode,
        onStart: begin,
      );
      begin();
      if (x == null) return;
      raw['exec'] = x;
      await _showReport(m, s, raw);
    }

    Future<void> summary() async {
      await begun.future.timeout(_cacheWait, onTimeout: () {});
      await run(mixedSummary);
    }

    if (short) begin();
    await Future.wait([
      if (!short) director(),
      summary(),
      for (final p in mixedParts)
        if (!short || p.id == 'details') run(p),
    ]);
    if (errors.isNotEmpty) throw errors.first;
  }

  /// Whether every part of a report is sent with the same start, so that
  /// Claude reads the transcript from its cache at a tenth of the price.
  bool _sharesTranscript(Settings s) =>
      isPlayEdition || (s.splitReport && s.effectiveLlm == 'claude');

  /// The director's report of [m]. The meeting is complete without it, so a
  /// failure is null: the report tab then offers to write it.
  /// [reportSystem]: the instructions the other parts of the report have,
  /// when it is written with them; its own rules then follow the transcript.
  Future<Map<String, dynamic>?> _execReport(
    Meeting m,
    Settings s,
    String transcript, {
    String? reportSystem,
    String mode = 'deep',
    void Function()? onStart,
  }) async {
    final clock = Stopwatch()..start();
    final lang = writeLangFor(m, s);
    final rules = execSystemPrompt(lang);
    // About three pages do not fit the quick mode's budget, and a report in
    // two languages is twice as long: cut off, it would be lost.
    final most =
        answerBudget(mode == 'quick' ? 'deep' : mode, transcript.length) *
        (writtenPair(lang) == null ? 1 : 2);
    try {
      final r = await retryTransient(
        () =>
            Analyzer.fromSettings(
              s,
              ofReport: reportSystem != null,
              meeting: m,
              part: 'exec',
              onStart: onStart,
            ).requestJson(
              system: reportSystem ?? rules,
              user: transcript,
              task: reportSystem == null ? null : separateTask(rules),
              schema: execSchema,
              hint: execHint,
              mode: mode,
              maxTokens: most.clamp(0, maxAnswerTokens),
            ),
        attempts: 3,
        delay: const Duration(seconds: 10),
        retryIf: isBusyOrOffline,
      );
      m.timings['exec'] = clock.elapsedMilliseconds;
      return execFrom(r['exec'], m.segments);
    } catch (e) {
      debugPrint('director report skipped: $e');
      return null;
    }
  }

  /// Writes only the director's report, for a meeting analysed before it
  /// existed or whose report failed. False when it could not be written.
  Future<bool> writeExecReport(String id) async {
    final s = Settings.instance;
    final m = await MeetingStore.instance.load(id);
    if (m == null || m.segments.isEmpty || isRunning(id)) return false;
    var transcript = transcriptForPrompt(m, glossary: s.contextText);
    final limit = contextLimit(s.llmChain);
    if (transcript.length > limit) {
      try {
        transcript = await condenseTranscript(
          m,
          Analyzer.fromSettings(s, fast: true, meeting: m),
          limit: limit,
          header: '',
        );
      } catch (e) {
        debugPrint('director report: transcript not shortened: $e');
        return false;
      }
    }
    var x = await _execReport(m, s, transcript);
    if (x == null) return false;
    if (reportLangs('${m.analysis?['report_lang']}').length > 1) {
      final both = await addSecondLanguage(m, s, {'exec': x});
      if (both?['exec'] case final Map<String, dynamic> e) x = e;
    }
    // The meeting may have been edited meanwhile: change only this part.
    final now = await MeetingStore.instance.load(id);
    if (now?.analysis == null) return false;
    now!.analysis = verifyAnalysis({...now.analysis!, 'exec': x}, now.segments);
    await _save(now);
    notifyListeners();
    return true;
  }

  /// Adds what became of the to-dos and decisions of earlier meetings. The
  /// report is complete without it, so a failure never fails the run.
  Future<void> _followUp(
    Meeting m,
    Settings s,
    String reportSystem,
    String transcript,
    String mode,
    List<EarlierItem> items,
    Object? before,
  ) async {
    final a = m.analysis;
    if (a == null) return;
    if (items.isEmpty) {
      a.remove('follow_up');
      return;
    }
    final clock = Stopwatch()..start();
    try {
      final rules = followUpSystem(writeLangFor(m, s));
      final shared = _sharesTranscript(s);
      final r =
          await Analyzer.fromSettings(
            s,
            ofReport: shared,
            meeting: m,
            part: 'follow_up',
          ).requestJson(
            system: shared ? reportSystem : rules,
            user: transcript,
            task: shared
                ? '${separateTask(rules)}\n\n${followUpTask(items)}'
                : followUpTask(items),
            schema: followUpSchema,
            hint: followUpHint,
            mode: mode,
          );
      m.analysis = verifyAnalysis({
        ...a,
        'follow_up': followUpEntries(
          r['follow_up'],
          items,
          m.segments,
          before: before,
        ),
      }, m.segments);
      m.timings['follow_up'] = clock.elapsedMilliseconds;
    } catch (e) {
      debugPrint('follow-up skipped: $e');
      if (before != null) a['follow_up'] = before;
    }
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

  /// Speech recognition for [m] (or the part of it spoken in [lang]): on
  /// the device when it was transcribed live there, when on device is the
  /// live choice in Settings, or when no cloud key is set, and the
  /// language's pack is installed; otherwise the cloud
  /// provider from Settings. With several languages spoken, the device
  /// uses the pack of the language the meeting started in.
  Future<SpeechToText> _sttFor(Meeting m, Settings s, {String? lang}) async {
    final want = lang ?? m.wholeLang ?? s.meetingLang;
    final noKey = !s.hasKey(s.sttKey);
    if (_wantsLocal(m, s)) {
      final packs = LocalPacks.instance;
      Future<LocalModel?> find() async =>
          await packs.modelFor(want) ??
          await packs.modelFor(m.meetingLang ?? s.meetingLang);
      var model = await find();
      // No key for an online service: the transcript can only be made on
      // the device, so its pack is fetched (or awaited) first.
      if (model == null && noKey) {
        final p = await _fetchPack(m, want);
        model = await find();
        if (model == null && p != null) {
          final queued = !packs.errors.containsKey(p.id);
          if (queued) _retryWhenPack(m.id, p.id);
          throw Exception(
            '${queued ? 'stt_pack_wifi' : 'stt_pack_failed'}|${p.name}',
          );
        }
      }
      if (model != null) return LocalStt(model);
    }
    return SpeechToText.fromSettings(s);
  }

  bool _wantsLocal(Meeting m, Settings s) =>
      m.liveStt == 'local' || s.liveStt == 'local' || !s.hasKey(s.sttKey);

  /// Whether the whole recording will be transcribed on the device.
  Future<bool> _transcribesLocally(Meeting m, Settings s) async {
    if (!_wantsLocal(m, s)) return false;
    if (!s.hasKey(s.sttKey)) return true;
    final want = m.wholeLang ?? s.meetingLang;
    return await LocalPacks.instance.modelFor(want) != null ||
        await LocalPacks.instance.modelFor(m.meetingLang ?? s.meetingLang) !=
            null;
  }

  /// Gets the pack meeting language [lang] needs and waits for it while it
  /// downloads (on Wi-Fi, or at once when small). Returns the pack, or
  /// null when no pack serves [lang].
  Future<LocalPack?> _fetchPack(Meeting m, String lang) async {
    final packs = LocalPacks.instance;
    final p = localPackFor(lang, packs.installed);
    if (p == null) return null;
    if (!packs.downloading.containsKey(p.id)) {
      try {
        await prefetchPackFor(lang);
      } catch (e) {
        debugPrint('pack fetch failed: $e');
      }
    }
    if (packs.downloading.containsKey(p.id)) {
      _step(m.id, 'pack');
      await packs.downloaded(p.id);
    }
    return p;
  }

  /// Transcribes meeting [id] again once pack [packId] is installed (it
  /// waits for Wi-Fi).
  void _retryWhenPack(String id, String packId) {
    if (!_packWaits.add(id)) return;
    final packs = LocalPacks.instance;
    late void Function() check;
    check = () async {
      if (!packs.installed.contains(packId)) return;
      packs.removeListener(check);
      _packWaits.remove(id);
      final m = await MeetingStore.instance.load(id);
      if (m == null || m.status != MeetingStatus.error || isRunning(id)) return;
      await process(id, transcribe: m.needsTranscript);
    };
    packs.addListener(check);
  }

  /// Completes a transcript made live: transcribes the parts live
  /// transcription missed, or the whole recording when it missed most of
  /// it, then tells speakers apart by voice when the provider could not.
  Future<List<Segment>> _finishLive(
    Meeting m,
    File audio,
    Settings s,
    List<String> keyterms,
  ) async {
    final id = m.id;
    var segs = List.of(m.segments);
    final total = m.durationSec > 0
        ? m.durationSec.toDouble()
        : (await audio.length() - 44) / 32000;
    final missed = m.liveGaps.fold<double>(0, (a, g) => a + g.end - g.start);
    if (segs.isEmpty || missed > total * .5) {
      // Live transcription mostly failed: transcribe the whole file.
      _step(id, 'upload');
      final stt = await _sttFor(m, s);
      final out = await stt.transcribe(
        audio,
        language: m.wholeLang ?? s.meetingLang,
        keyterms: keyterms,
        onProgress: (p) => _step(id, p),
        durationSec: total,
      );
      m.sttProvider = stt is LocalStt ? 'local' : s.effectiveStt;
      m.deviceSpans = [];
      m.liveGaps = [];
      m.livePending = false;
      if (stt is! LocalStt) return out;
      _step(id, 'voices');
      return _apart(m, _unknown(out), audio, m.wholeLang ?? s.meetingLang);
    }
    m.sttProvider = m.liveStt;
    final again = await _hearAgain(m, audio, s, keyterms, total);
    if (again != null) {
      m.liveGaps = [];
      m.livePending = false;
      return again;
    }
    final left = <MicGap>[];
    if (m.liveGaps.isNotEmpty) {
      _step(id, 'gaps');
      // One recogniser per language: the language may have been switched
      // while recording.
      final stts = <String, SpeechToText>{};
      for (final (i, g) in m.liveGaps.indexed) {
        if (g.end - g.start < .5) continue;
        final lang = m.langAt(g.start) ?? s.meetingLang;
        final a = (g.start - .5).clamp(0.0, total);
        final b = g.end + .5;
        final tmp = '${audio.parent.path}/gap_$i.wav';
        try {
          final piece = await sliceWav(audio.path, a, b, tmp);
          final stt = stts[lang] ??= await _sttFor(m, s, lang: lang);
          final got = await stt.transcribe(
            piece,
            language: lang,
            keyterms: keyterms,
          );
          for (final x in got) {
            final start = x.start + a;
            // The padding overlaps live lines: keep those, not doubles.
            if (start < g.start - .3 || start > g.end + .3) continue;
            segs.add(
              Segment(
                // Its labels are not those of the live service.
                speaker: unknownSpeaker,
                text: x.text,
                start: start,
                end: x.end + a,
                confidence: x.confidence,
                unsure: x.unsure,
              ),
            );
          }
        } catch (e) {
          // Kept for a later try; the analysis goes on with what there is.
          debugPrint('live gap $i not transcribed: $e');
          left.add(g);
        } finally {
          try {
            await File(tmp).delete();
          } catch (_) {}
        }
      }
    }
    segs.sort((x, y) => x.start.compareTo(y.start));
    // What the device heard has no speakers of its own.
    if (!liveHasSpeakers(m.liveStt!)) segs = _unknown(segs);
    if (segs.any((x) => x.speaker == unknownSpeaker)) {
      _step(id, 'voices');
      segs = await _apart(m, segs, audio, m.wholeLang ?? s.meetingLang);
    }
    m.liveGaps = left;
    m.livePending = false;
    return segs;
  }

  /// Meetings whose learned fixes were made before the translation.
  final _fixed = <String>{};

  List<Segment> _unknown(List<Segment> segs) => [
    for (final x in segs) x.withSpeaker(unknownSpeaker),
  ];

  /// [tellSpeakersApart] for the lines [segs] of [m], spoken in [lang].
  Future<List<Segment>> _apart(
    Meeting m,
    List<Segment> segs,
    File audio,
    String lang,
  ) async {
    final s = Settings.instance;
    final spoken = translateSpoken(lang);
    final reader = translateReader(s), other = translateOther(s);
    final again =
        segs.any((x) => x.translation != null) &&
        await canTranslate(spoken, reader, other);
    return tellSpeakersApart(
      segs,
      audio.path,
      math.max(m.durationSec.toDouble(), segs.lastOrNull?.end ?? 0),
      langs: spokenParts(lang),
      translate: !again
          ? null
          : (lines) => translateLines(
              lines,
              spoken: spoken,
              reader: reader,
              other: other,
              terms: pairsFor(ProjectStore.instance.tree.projectOf(m.id)),
              limit: Duration(seconds: 60 + lines.length * 2),
            ),
    );
  }

  /// Makes the pack for afterwards, when there is one.
  @visibleForTesting
  static SpeechToText Function(LocalModel) hearAgainWith = (model) =>
      LocalStt(model, slowest: 1);

  /// Transcribes a meeting that was transcribed live on the device once
  /// more, with the better pack a phone only uses afterwards. Null when
  /// there is none or it did not work out: the live lines then stay. Lines
  /// translated during the meeting are translated again, or kept too.
  Future<List<Segment>?> _hearAgain(
    Meeting m,
    File audio,
    Settings s,
    List<String> keyterms,
    double total,
  ) async {
    if (m.liveStt != 'local' || m.heardAgain) return null;
    final lang = m.wholeLang ?? s.meetingLang;
    final spoken = translateSpoken(lang);
    final reader = translateReader(s), other = translateOther(s);
    final had = translatedShare(m.segments);
    try {
      final model = await LocalPacks.instance.modelForAfterwards(lang);
      if (model == null) return null;
      // New lines could not be translated: do not hear it all for nothing.
      if (had > 0 && !await canTranslate(spoken, reader, other)) return null;
      m.heardAgain = true;
      await MeetingStore.instance.save(m);
      _step(m.id, 'rehear');
      final out = await hearAgainWith(model).transcribe(
        audio,
        language: lang,
        keyterms: keyterms,
        durationSec: total,
      );
      int letters(List<Segment> l) => l.fold(0, (n, x) => n + x.text.length);
      // Far less than was heard live: something went wrong.
      if (letters(out) * 2 < letters(m.segments)) return null;
      var lines = out;
      if (had > 0) {
        _step(m.id, 'retranslate');
        // First the words are put right, so that they are translated right.
        lines = keepSpokenLines(lines, lang);
        if (s.autoGlossary) {
          lines = applyLearnedFixes(lines, fixesFor(s, lang)).segments;
        }
        final memory = await memoryFor(m);
        lines = await translateLines(
          lines,
          spoken: spoken,
          reader: reader,
          other: other,
          terms: pairsFor(ProjectStore.instance.tree.projectOf(m.id)),
          names: {
            for (final a in m.attendees) a.name,
            for (final p in memory.people) p.name,
            ...s.knownPeople,
          }.where((n) => n.trim().isNotEmpty).toList(),
          limit: Duration(seconds: math.max(120, total ~/ 2)),
        );
        // Much less is translated than before: the reader would lose more.
        if (translatedShare(lines) < had * .8) return null;
        m.translatedOnPc = TranslateEngine.instance.onThisPc;
        m.translatedByAi =
            TranslateEngine.instance.byAi &&
            !TranslateEngine.instance.onlyStreams;
        if (s.autoGlossary) _fixed.add(m.id);
      }
      _step(m.id, 'voices');
      return await _apart(m, _unknown(lines), audio, lang);
    } catch (e) {
      debugPrint('not heard again: $e');
      return null;
    }
  }

  /// Finds the meeting's names and terms, fixes clear mishearings of them in
  /// the transcript and remembers them for later recordings. Optional: a
  /// failure here never stops the analysis.
  Future<void> _learnTerms(
    Meeting m,
    Analyzer analyzer,
    Settings s,
    List<String> known,
  ) async {
    try {
      await _termPass(m, analyzer, s, known);
    } catch (e) {
      debugPrint('term pass skipped: $e');
    }
  }

  Future<void> _termPass(
    Meeting m,
    Analyzer analyzer,
    Settings s,
    List<String> known,
  ) async {
    var terms = <String>[];
    var guesses = <String, String>{};
    var from = 0;
    // Notes made while recording already cover most of the meeting: use
    // them, and send only the lines after them.
    if (m.liveChunks.isNotEmpty) {
      final merged = mergeChunks(m.segments, m.liveChunks);
      m.segments = merged.segments;
      terms = [...merged.terms];
      guesses = {...merged.guesses};
      await s.learnMeanings(merged.meanings);
      from = m.segments.indexWhere((x) => x.start >= merged.coveredUntil - 1);
      if (from < 0) from = m.segments.length;
    }
    if (from < m.segments.length) {
      try {
        final view = from == 0
            ? m
            : Meeting(
                id: m.id,
                title: m.title,
                createdAt: m.createdAt,
                audioFile: m.audioFile,
                durationSec: m.durationSec,
                segments: m.segments.sublist(from),
                speakerNames: m.speakerNames,
              );
        final res = await analyzer.extractTerms(
          '${knownTermsHeader(s, [...terms, ...known])}'
          '${await _dictHints(view, s)}'
          '\n${transcriptForPrompt(view)}',
        );
        // Line numbers of a tail count from its first line.
        final corrections = [
          for (final c in (res['corrections'] as List?) ?? const [])
            if (c is Map)
              {...c, 'seg': ((c['seg'] as num?)?.toInt() ?? 0) + from},
        ];
        m.segments = applyCorrections(m.segments, corrections).segments;
        for (final t in (res['terms'] as List?) ?? const []) {
          final term = '$t'.trim();
          if (term.isNotEmpty && !terms.contains(term)) terms.add(term);
        }
        await s.learnMeanings(parseMeanings(res['meanings']));
        for (final g in (res['speakers'] as List?) ?? const []) {
          if (g is Map && '${g['name'] ?? ''}'.trim().isNotEmpty) {
            guesses.putIfAbsent('${g['label']}', () => '${g['name']}'.trim());
          }
        }
      } catch (e) {
        debugPrint('term pass skipped: $e');
      }
    }
    m.terms = terms.take(60).toList();
    await s.learnTerms(m.terms);
    final labels = m.segments.map((x) => x.speaker).toSet();
    m.speakerGuesses = {
      for (final e in guesses.entries)
        if (labels.contains(e.key)) e.key: e.value,
    };
  }

  /// See [peopleNote]; the report is written without it if need be.
  Future<String> _peopleNote(Meeting m) async {
    try {
      return peopleNote(m, await PeopleStore.instance.load());
    } catch (e) {
      debugPrint('people notes skipped: $e');
      return '';
    }
  }

  /// Speaker sides from the levels kept while recording (see
  /// channel_split.dart), or null when there are none.
  Future<({List<Segment> segments, Map<String, String> sides})?> _bySide(
    Meeting m,
  ) async {
    try {
      final dir = (await MeetingStore.instance.dirFor(m.id)).path;
      final levels = await SideLevels.read('$dir/$channelLevelsFile');
      if (levels == null) return null;
      final r = labelBySide(m.segments, levels);
      debugPrint('pipeline: speaker sides ${r.sides}');
      return r;
    } catch (e) {
      debugPrint('speaker sides skipped: $e');
      return null;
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
    ...sttKeyterms(s.hearingText, const []),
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
        [...m.terms, ...sttKeyterms(s.hearingText, const [])],
        meanings: s.termMeanings,
        transcript: m.segments.map((x) => x.text).join('\n'),
      );
    } catch (e) {
      debugPrint('dictionary notes skipped: $e');
      return '';
    }
  }

  final Map<String, List<String>> _plans = {};

  /// How many times a report was written for each meeting in this session,
  /// so Undo can tell that a report arrived after an edit (see applyUndo).
  final Map<String, int> _reportRuns = {};
  int reportRun(String id) => _reportRuns[id] ?? 0;

  /// The same for transcripts.
  final Map<String, int> _transcriptRuns = {};
  int transcriptRun(String id) => _transcriptRuns[id] ?? 0;
  final Map<String, String> _titles = {};
  final Map<String, int> _autoRetries = {};

  /// Meetings waiting for a language pack before they are transcribed.
  final Set<String> _packWaits = {};

  void _retryWhenOnline(String id) {
    _autoRetries[id] = (_autoRetries[id] ?? 0) + 1;
    StreamSubscription<List<ConnectivityResult>>? sub;
    sub = Connectivity().onConnectivityChanged.listen((r) async {
      if (r.every((x) => x == ConnectivityResult.none)) return;
      await sub?.cancel();
      // Give the connection a moment to settle.
      await Future.delayed(const Duration(seconds: 5));
      final m = await MeetingStore.instance.load(id);
      if (m == null || m.status != MeetingStatus.error || isRunning(id)) return;
      await process(id, transcribe: m.needsTranscript);
    });
  }

  void _step(String id, String step) {
    running[id] = step;
    notifyListeners();
    // "Step 2/4: ..." in the processing notification.
    final plan = _plans[id] ?? const [];
    final group = switch (step) {
      'upload' ||
      'transcribe' ||
      'gaps' ||
      'rehear' ||
      'retranslate' => 'transcribe',
      _ => step,
    };
    final n = plan.indexOf(group) + 1;
    final title = _titles[id] ?? '';
    KeepAlive.instance.updateProcessing(
      title: title.isEmpty ? t('processing_notif') : title,
      text: n > 0
          ? '${t('notif_step').replaceAll('{n}', '$n').replaceAll('{total}', '${plan.length}')} ${t('step_$step')}'
          : t('step_$step'),
    );
  }
}

/// Has the service [m] began with transcribe [span], which the device heard
/// while there was no network. Only when the user asks: it is paid for.
/// Lines come translated when those of the device were.
Future<List<Segment>> hearSpanOnline(Meeting m, MicGap span) async {
  final s = Settings.instance;
  if (isPlayEdition) return _hearSpanManaged(m, span, s);
  final provider = m.liveStt!;
  Usage.instance.check(
    free: s.isFree,
    newMeeting: false,
    requests: 1,
    providers: {provider},
  );
  final path = await MeetingStore.instance.audioPath(m);
  final from = math.max(0.0, span.start - .5);
  final piece = await clipAudio(
    path,
    from,
    span.end + .5,
    '${File(path).parent.path}/again_${span.start.round()}',
  );
  // Never the whole recording instead of a part.
  if (piece == null) throw Exception('rehear_failed');
  final memory = await memoryFor(m);
  final lang = m.langAt(span.start) ?? s.meetingLang;
  final List<Segment> got;
  try {
    got = await SpeechToText.named(s, provider).transcribe(
      piece,
      language: lang,
      keyterms: hearingTerms(s, m, memory),
      durationSec: span.end + .5 - from,
    );
  } finally {
    try {
      await piece.delete();
    } catch (_) {}
  }
  var lines = [
    for (final x in got)
      Segment(
        speaker: x.speaker,
        text: x.text,
        start: x.start + from,
        end: x.end + from,
        confidence: x.confidence,
        unsure: x.unsure,
        lang: x.lang,
      ),
  ].where((x) => inSpans([span], x)).toList();
  lines = keepSpokenLines(lines, lang);
  if (s.autoGlossary) {
    lines = applyLearnedFixes(lines, s.learnedFixes).segments;
  }
  if (lines.isEmpty) throw Exception('no_speech');
  final had = m.segments.any(
    (x) => x.translation != null && inSpans([span], x),
  );
  if (!had) return lines;
  try {
    return await translateLines(
      lines,
      spoken: translateSpoken(lang),
      reader: translateReader(s),
      other: translateOther(s),
      terms: pairsFor(ProjectStore.instance.tree.projectOf(m.id)),
      limit: Duration(seconds: math.max(60, (span.end - span.start) ~/ 1)),
    );
  } catch (e) {
    debugPrint('not translated again: $e');
    return lines;
  }
}

/// Tests give their own connection.
@visibleForTesting
ManagedSonioxLive Function(ManagedSonioxLive)? spanConnectionForTest;

/// [hearSpanOnline] in the commercial edition: with a key from the server,
/// which allows it once for each part. The translation comes with the words.
Future<List<Segment>> _hearSpanManaged(
  Meeting m,
  MicGap span,
  Settings s,
) async {
  final memory = await memoryFor(m);
  final lang = m.langAt(span.start) ?? s.meetingLang;
  var c = ManagedSonioxLive(
    meeting: meetingKey(m.id),
    position: () => m.durationSec.toDouble(),
    part: (span.start, span.end),
    language: lang,
    terms: hearingTerms(s, m, memory),
  );
  c = spanConnectionForTest?.call(c) ?? c;
  if (m.segments.any((x) => x.translation != null && inSpans([span], x))) {
    streamTranslation(
      c,
      spoken: translateSpoken(lang),
      reader: translateReader(s),
      other: translateOther(s),
      terms: pairsFor(ProjectStore.instance.tree.projectOf(m.id)),
    );
  }
  var lines = (await hearPart(
    c,
    await MeetingStore.instance.audioPath(m),
    math.max(0, span.start - .5),
    span.end + .5,
  )).where((x) => inSpans([span], x)).toList();
  lines = keepSpokenLines(lines, lang);
  if (s.autoGlossary) {
    lines = applyLearnedFixes(lines, s.learnedFixes).segments;
  }
  if (lines.isEmpty) throw Exception('no_speech');
  return lines;
}

/// Seconds of [m], [secs] long, that the live service was paid to hear: not
/// those the device heard in its place.
double onlineSec(Meeting m, double secs) => math.max(
  0,
  m.deviceSpans.fold(secs, (left, g) => left - (g.end - g.start)),
);

/// Tells the speakers of [segs] apart on this device: A, B, C... within this
/// meeting. Only lines of [unknownSpeaker] are labelled, and parted where
/// somebody else goes on; those a service has labelled keep their label.
/// Without the voice model the unknown lines are all by one speaker.
///
/// [translate] puts back the translation of the lines that were parted; null
/// keeps translated lines whole.
Future<List<Segment>> tellSpeakersApart(
  List<Segment> segs,
  String path,
  double total, {
  List<String> langs = const [],
  Future<List<Segment>> Function(List<Segment>)? translate,
}) async {
  if (!segs.any((s) => s.speaker == unknownSpeaker)) return segs;
  try {
    await fetchVoiceModel();
    final turns = await speakerTurns(path, total);
    if (turns != null && turns.isNotEmpty) {
      final whole = labelByTurns(
        segs,
        turns,
        langs: langs,
        part: (s) => s.translation == null,
      );
      if (translate == null) return whole;
      final parted = labelByTurns(segs, turns, langs: langs);
      final lost = [
        for (final (i, s) in parted.indexed)
          if (s.translation == null &&
              segs.any(
                (x) =>
                    x.translation != null &&
                    x.start <= s.start &&
                    x.end >= s.end,
              ))
            i,
      ];
      if (lost.isEmpty) return parted;
      try {
        final again = await translate([for (final i in lost) parted[i]]);
        for (final (k, i) in lost.indexed) {
          if (again[k].translation == null) return whole;
          parted[i] = again[k];
        }
        return parted;
      } catch (e) {
        debugPrint('parted lines not translated: $e');
        return whole;
      }
    }
  } catch (e) {
    debugPrint('speakers not told apart: $e');
  }
  // With labels of a service around, unknown says more than a wrong name.
  if (segs.any((s) => s.speaker != unknownSpeaker)) return segs;
  return [for (final s in segs) s.withSpeaker('A')];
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
