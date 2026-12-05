import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../settings.dart';
import '../storage.dart';
import 'llm.dart';
import 'prompts.dart';
import 'stt.dart';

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
          onProgress: (p) => _step(id, p),
        );
        m.sttProvider = s.sttProvider;
        if (m.durationSec == 0 && m.segments.isNotEmpty) {
          m.durationSec = m.segments.last.end.round();
        }
        await store.save(m);
      }
      if (m.segments.isEmpty) {
        throw Exception('no_speech');
      }
      _step(id, 'analyze');
      m.status = MeetingStatus.analyzing;
      await store.save(m);
      final analyzer = Analyzer.fromSettings(s);
      final useMode = mode ?? s.analysisMode;
      final result = await analyzer.analyze(
        system: analysisSystemPrompt(
          s.outputLang,
          mode: useMode,
          meetingType: s.meetingType,
        ),
        transcript: transcriptForPrompt(m, glossary: s.glossary),
        mode: useMode,
      );
      m.analysis = result;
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
    }
  }

  void _step(String id, String step) {
    running[id] = step;
    notifyListeners();
  }
}
