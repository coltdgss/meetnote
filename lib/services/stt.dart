import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models.dart';
import '../settings.dart';
import 'audio_clip.dart';
import 'gemini.dart';
import 'http_util.dart';
import 'usage.dart';
import '../languages.dart';

/// Turns an audio file into speaker-labelled segments.
abstract class SpeechToText {
  /// [resumeJob] is a job id an earlier, cut-off run saved through [onJob];
  /// a provider that runs jobs picks it up instead of starting again.
  /// [onJob] is told the id once a job is submitted, and null once that job
  /// is finished or failed for good. Providers without jobs ignore both.
  /// [durationSec], when known, lets a provider split a long recording.
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  });

  static SpeechToText fromSettings(Settings s) {
    return named(s, s.effectiveStt);
  }

  /// The service [provider], with the user's key.
  static SpeechToText named(Settings s, String provider) {
    final key = s.key(Settings.keyFor(provider));
    if (key == null) throw ApiException('Settings', 'missing_stt_key');
    return switch (provider) {
      'gemini' => GeminiStt(key, s.geminiModel),
      'soniox' => SonioxStt(key),
      _ => AssemblyAiStt(key),
    };
  }
}

/// AssemblyAI: upload, submit with speaker_labels, poll until completed.
class AssemblyAiStt implements SpeechToText {
  AssemblyAiStt(this.apiKey, {this.pollEvery = const Duration(seconds: 4)});
  final String apiKey;

  /// Wait between two status checks (shorter in tests).
  final Duration pollEvery;
  static const _base = 'https://api.assemblyai.com';
  static const provider = 'AssemblyAI';

  Map<String, String> get _auth => {'authorization': apiKey};

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    if (resumeJob != null && resumeJob.isNotEmpty) {
      onProgress?.call('transcribe');
      try {
        return await _poll(resumeJob, onJob);
      } on _JobGone {
        // The saved job no longer exists or failed: start a new one.
        onJob?.call(null);
      }
    }
    onProgress?.call('upload');
    // A dropped connection or a timeout sends the file again (AssemblyAI
    // cannot continue an upload part-way).
    final up = await retryTransient(
      () async => decodeJson(
        provider,
        await postFile(Uri.parse('$_base/v2/upload'), {
          ..._auth,
          'content-type': 'application/octet-stream',
        }, audio),
      ),
      attempts: 3,
    );
    final audioUrl = up['upload_url'] as String;

    onProgress?.call('transcribe');
    final mix = mixParts(language);
    Map<String, dynamic> request(
      List<String> terms, {
      bool limit = true,
      bool newest = false,
      bool expect = false,
    }) => {
      'audio_url': audioUrl,
      // STT-3.7 handles code switching; Universal-2 is the fallback.
      'speech_models': [
        if (!expect) 'assemblyai-stt-3-7',
        if (!newest) 'universal-2',
      ],
      'speaker_labels': true,
      'punctuate': true,
      'format_text': true,
      // A mix: only the chosen languages, switching even mid-sentence.
      if (mix.isNotEmpty && limit) 'language_codes': mix,
      if (mix.isNotEmpty && !limit) ...{
        'language_detection': true,
        'language_detection_options': {
          'code_switching': true,
          if (expect) 'expected_languages': mix,
        },
      },
      if (language == 'auto') 'language_detection': true,
      if (language != 'auto' && mix.isEmpty) 'language_code': language,
      // Names and terms the recognizer should prefer (Universal-2 takes 200).
      if (terms.isNotEmpty) 'keyterms_prompt': terms.take(200).toList(),
    };
    // Tried in order until one is accepted: a mix may be refused as a
    // language list (Universal-2 takes only English plus one), so STT-3.7
    // is asked alone before the languages are left open, and the terms may
    // be refused for a language.
    final tries = [
      request(keyterms),
      if (mix.isNotEmpty) request(keyterms, newest: true),
      if (mix.isNotEmpty && keyterms.isNotEmpty)
        request(const [], newest: true),
      // Languages STT-3.7 does not know: the older model, told to expect them.
      if (mix.isNotEmpty) request(keyterms, limit: false, expect: true),
      if (mix.isNotEmpty) request(keyterms, limit: false),
      if (keyterms.isNotEmpty) request(const [], limit: mix.isEmpty),
    ];
    Map<String, dynamic>? job;
    for (final (i, body) in tries.indexed) {
      try {
        job = await postJson(
          provider,
          Uri.parse('$_base/v2/transcript'),
          _auth,
          body,
        );
        break;
      } on ApiException {
        if (i == tries.length - 1) rethrow;
      }
    }
    final id = job!['id'] as String;
    onJob?.call(id);
    try {
      return await _poll(id, onJob);
    } on _JobGone catch (e) {
      onJob?.call(null);
      throw ApiException(provider, e.message);
    }
  }

  /// Waits for job [id] and reads its result. Throws [_JobGone] when the job
  /// is unknown or failed, so it is never waited for again.
  Future<List<Segment>> _poll(String id, void Function(String?)? onJob) async {
    // Long meetings take a while; give up after about 3 hours.
    final maxPolls =
        (const Duration(hours: 3).inMilliseconds /
                (pollEvery.inMilliseconds == 0 ? 1 : pollEvery.inMilliseconds))
            .ceil();
    for (var polls = 0; ; polls++) {
      if (polls > maxPolls) {
        throw ApiException(provider, 'Transcription is taking too long');
      }
      if (polls > 0) await Future.delayed(pollEvery);
      final Map<String, dynamic> t;
      try {
        t = await retryTransient(
          () => getJson(provider, Uri.parse('$_base/v2/transcript/$id'), _auth),
        );
      } on ApiException catch (e) {
        // 400/404: the job is unknown (deleted, or made with another key).
        if (e.status == 400 || e.status == 404) {
          throw _JobGone(e.message);
        }
        rethrow;
      }
      final status = t['status'];
      if (status == 'error') {
        throw _JobGone('${t['error'] ?? 'Transcription failed'}');
      }
      if (status != 'completed') continue;
      onJob?.call(null);
      await Usage.instance.record(
        'assemblyai',
        audioSec: ((t['audio_duration'] as num?) ?? 0).toDouble(),
      );
      final utterances = (t['utterances'] as List?) ?? [];
      if (utterances.isEmpty && (t['text'] as String? ?? '').isNotEmpty) {
        return [
          Segment(
            speaker: 'A',
            text: t['text'] as String,
            start: 0,
            end: ((t['audio_duration'] as num?) ?? 0).toDouble(),
          ),
        ];
      }
      return utterances.map((u) {
        final m = u as Map<String, dynamic>;
        return Segment(
          speaker: '${m['speaker']}',
          text: '${m['text']}',
          start: ((m['start'] as num?) ?? 0) / 1000,
          end: ((m['end'] as num?) ?? 0) / 1000,
          confidence: (m['confidence'] as num?)?.toDouble(),
          unsure: unsureWords(m['words']),
        );
      }).toList();
    }
  }
}

/// Soniox (stt-async-v6): upload, submit, poll, read the words, then delete
/// what was uploaded. Knows speakers and several languages in one sentence,
/// and is told the names and terms to listen for.
class SonioxStt implements SpeechToText {
  SonioxStt(this.apiKey, {this.pollEvery = const Duration(seconds: 4)});
  final String apiKey;

  /// Wait between two status checks (shorter in tests).
  final Duration pollEvery;
  static const _base = 'https://api.soniox.com/v1';
  static const provider = 'Soniox';
  static const model = 'stt-async-v6';

  Map<String, String> get _auth => {'authorization': 'Bearer $apiKey'};

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    if (resumeJob != null && resumeJob.isNotEmpty) {
      onProgress?.call('transcribe');
      try {
        return await _poll(resumeJob, onJob);
      } on _JobGone {
        onJob?.call(null);
      }
    }
    onProgress?.call('upload');
    final fileId = await retryTransient(() => _upload(audio), attempts: 3);

    onProgress?.call('transcribe');
    final langs = spokenParts(language);
    Map<String, dynamic> request({required bool strict}) => {
      'model': model,
      'file_id': fileId,
      if (langs.isNotEmpty) ...{
        'language_hints': langs,
        // Unclear speech is not written in any other language.
        if (strict) 'language_hints_strict': true,
      },
      'enable_speaker_diarization': true,
      'enable_language_identification': true,
      if (keyterms.isNotEmpty)
        'context': {'terms': keyterms.take(100).toList()},
    };
    Future<Map<String, dynamic>> submit({required bool strict}) => postJson(
      provider,
      Uri.parse('$_base/transcriptions'),
      _auth,
      request(strict: strict),
    );
    final String id;
    try {
      Map<String, dynamic> job;
      try {
        job = await submit(strict: langs.isNotEmpty);
      } on ApiException catch (e) {
        // Languages it cannot be held to are only hinted.
        if (langs.isEmpty || e.status != 400) rethrow;
        job = await submit(strict: false);
      }
      id = '${job['id']}';
    } catch (_) {
      await _delete('files/$fileId');
      rethrow;
    }
    onJob?.call(id);
    try {
      return await _poll(id, onJob);
    } on _JobGone catch (e) {
      onJob?.call(null);
      throw ApiException(provider, e.message);
    }
  }

  Future<String> _upload(File audio) async {
    final req = http.MultipartRequest('POST', Uri.parse('$_base/files'))
      ..headers.addAll(_auth)
      // A plain name: the recording's own may say what the meeting is about.
      ..files.add(
        http.MultipartFile(
          'file',
          audio.openRead(),
          await audio.length(),
          filename: 'audio.${audio.path.split('.').last.toLowerCase()}',
        ),
      );
    final wait = uploadTimeout(req.contentLength);
    final sent = await httpClient.send(req).timeout(wait);
    final res = await http.Response.fromStream(sent).timeout(wait);
    return '${decodeJson(provider, res)['id']}';
  }

  /// Waits for job [id] and reads its result. Throws [_JobGone] when the job
  /// is unknown or failed, so it is never waited for again.
  Future<List<Segment>> _poll(String id, void Function(String?)? onJob) async {
    final waited = Stopwatch()..start();
    for (var first = true; ; first = false) {
      if (waited.elapsed > const Duration(hours: 3)) {
        throw ApiException(provider, 'Transcription is taking too long');
      }
      if (!first) await Future.delayed(pollEvery);
      final job = await _get('transcriptions/$id');
      final status = job['status'];
      if (status == 'error') {
        await _clean(id, job['file_id']);
        throw _JobGone('${job['error_message'] ?? 'Transcription failed'}');
      }
      if (status != 'completed') continue;
      final res = await _get('transcriptions/$id/transcript');
      onJob?.call(null);
      await Usage.instance.record(
        'soniox',
        audioSec: ((job['audio_duration_ms'] as num?) ?? 0) / 1000,
      );
      await _clean(id, job['file_id']);
      return sonioxSegments((res['tokens'] as List?) ?? const []);
    }
  }

  Future<Map<String, dynamic>> _get(String path) async {
    try {
      return await retryTransient(
        () => getJson(provider, Uri.parse('$_base/$path'), _auth),
      );
    } on ApiException catch (e) {
      // Unknown: deleted, or made with another key.
      if (e.status == 400 || e.status == 404) throw _JobGone(e.message);
      rethrow;
    }
  }

  /// Soniox keeps the sound and the text for 30 days unless they are deleted.
  Future<void> _clean(String id, Object? fileId) async {
    await _delete('transcriptions/$id');
    if (fileId != null) await _delete('files/$fileId');
  }

  Future<void> _delete(String path) async {
    try {
      await httpClient
          .delete(Uri.parse('$_base/$path'), headers: _auth)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // Left to go by itself after 30 days.
    }
  }
}

final _sentenceEnd = RegExp(r'[.?!。？！…]\s*$');

/// Puts the pieces of words Soniox answers with together into lines: a new
/// one for another speaker, after a pause, and at the end of a sentence once
/// the line is [long] seconds.
List<Segment> sonioxSegments(List tokens, {double long = 15}) {
  final out = <Segment>[];
  final labels = <String, String>{};
  final line = StringBuffer();
  final words = <Map<String, dynamic>>[];
  var speaker = 'A';
  var start = 0.0, end = 0.0, sure = 0.0;
  var count = 0;
  void flush() {
    final text = line.toString().trim();
    if (text.isNotEmpty) {
      out.add(
        Segment(
          speaker: speaker,
          text: text,
          start: start,
          end: end,
          confidence: count == 0 ? null : sure / count,
          unsure: unsureWords(words),
        ),
      );
    }
    line.clear();
    words.clear();
    sure = 0;
    count = 0;
  }

  for (final t in tokens) {
    if (t is! Map) continue;
    final text = '${t['text'] ?? ''}';
    if (text.isEmpty || text == '<end>' || text == '<fin>') continue;
    final who = labels.putIfAbsent(
      '${t['speaker'] ?? ''}',
      () => String.fromCharCode(65 + labels.length % 26),
    );
    final from = ((t['start_ms'] as num?) ?? end * 1000) / 1000;
    final to = ((t['end_ms'] as num?) ?? from * 1000) / 1000;
    if (line.isNotEmpty &&
        (who != speaker ||
            from - end > 1.5 ||
            (end - start >= long && _sentenceEnd.hasMatch('$line')))) {
      flush();
    }
    if (line.isEmpty) {
      speaker = who;
      start = from;
    }
    line.write(text);
    end = to;
    final c = (t['confidence'] as num?)?.toDouble();
    if (c == null) continue;
    sure += c;
    count++;
    // A piece goes on with the word before it unless it begins with a space;
    // writing without spaces has a word in each piece.
    final joins =
        words.isNotEmpty && !text.startsWith(' ') && !_noSpaces.hasMatch(text);
    if (joins) {
      final w = words.last;
      w['text'] = '${w['text']}$text';
      if (c < (w['confidence'] as double)) w['confidence'] = c;
    } else {
      words.add({'text': text, 'confidence': c});
    }
  }
  flush();
  return out;
}

final _noSpaces = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}]',
  unicode: true,
);

/// A saved job that cannot be waited for any more.
class _JobGone implements Exception {
  _JobGone(this.message);
  final String message;
}

/// Gemini: one model listens to the audio and writes a diarized transcript.
class GeminiStt implements SpeechToText {
  GeminiStt(
    this.apiKey,
    this.model, {
    this.retryWait = const Duration(seconds: 10),
    this.clip = clipAudio,
  });
  final String apiKey;
  final String model;

  /// Pause before asking a busy model again (shorter in tests).
  final Duration retryWait;

  /// Cuts a part of a recording into its own file (see [clipAudio]).
  final ClipAudio clip;

  /// Seconds each cut part runs past its end.
  static const clipOverlap = 15.0;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    final g = GeminiClient(apiKey);
    final windows = geminiWindows(durationSec);
    // Parts finished by an earlier run that was cut off are not paid for
    // again.
    final saved = GeminiProgress.parse(resumeJob, windows.length);
    final out = <Segment>[...?saved?.segments];
    final first = saved?.done ?? 0;
    // A long recording is cut on the phone and each part sent on its own:
    // Gemini counts every second of audio it is given, so sending the
    // whole file for every 30-minute part cost several times more and hit
    // the per-minute token limit. Where cutting is not possible the whole
    // file is sent once and each request names its part.
    var canClip = windows.length > 1;
    ({String uri, String mimeType})? whole;
    for (final (i, w) in windows.indexed) {
      if (i < first) continue;
      final last = i == windows.length - 1;
      // A little more than the part, so a sentence on the border is heard
      // to its end.
      final from = w.$1;
      final to = last ? w.$2 : w.$2 + clipOverlap;
      File? piece;
      if (canClip) {
        piece = await clip(
          audio.path,
          from,
          to,
          '${audio.parent.path}/part_$i',
        );
        canClip = piece != null;
      }
      final ({String uri, String mimeType}) file;
      try {
        onProgress?.call('upload');
        file = piece != null
            ? await g.uploadFile(piece)
            : (whole ??= await g.uploadFile(audio));
      } finally {
        if (piece != null) {
          try {
            await piece.delete();
          } catch (_) {}
        }
      }
      onProgress?.call('transcribe');
      // A busy or rate-limited model is asked again after a pause; the
      // parts already done stay.
      final res = await retryTransient(
        () => g.generateJson(
          model: model,
          parts: [
            {
              'file_data': {'mime_type': file.mimeType, 'file_uri': file.uri},
            },
            {
              'text': geminiSttPrompt(
                language,
                keyterms,
                window: windows.length > 1 && piece == null ? w : null,
                speakers: speakerSamples(out),
              ),
            },
          ],
        ),
        attempts: 4,
        delay: retryWait,
        retryIf: isBusyOrOffline,
      );
      final lines = [
        for (final e in (res['segments'] as List?) ?? const [])
          if (e is Map) e,
      ];
      if (piece != null) {
        // Times in a cut part count from where it was cut. A line is kept
        // when it begins inside the part and after the last line already
        // written, so the overlap gives no doubles.
        final after = out.isEmpty ? -1.0 : out.last.end - .5;
        for (final e in lines) {
          final start = (parseTime(e['start']) ?? 0) + from;
          final seg = Segment(
            speaker: '${e['speaker'] ?? 'A'}',
            text: '${e['text'] ?? ''}',
            start: start,
            end: (parseTime(e['end']) ?? parseTime(e['start']) ?? 0) + from,
          );
          if (seg.text.trim().isEmpty) continue;
          if (!last && start >= w.$2) continue;
          if (start < after) continue;
          out.add(seg);
        }
      } else {
        // Lines the part before already wrote.
        final before = out.isEmpty ? -1.0 : out.last.start;
        // A part answered with times from its own start (none of them falls
        // inside the part) is moved to where the part begins.
        final shift =
            i > 0 &&
                lines.isNotEmpty &&
                lines.every((e) => (parseTime(e['start']) ?? 0) < w.$1 - 2)
            ? w.$1
            : 0.0;
        for (final e in lines) {
          final start = (parseTime(e['start']) ?? 0) + shift;
          final seg = Segment(
            speaker: '${e['speaker'] ?? 'A'}',
            text: '${e['text'] ?? ''}',
            start: start,
            end: (parseTime(e['end']) ?? parseTime(e['start']) ?? 0) + shift,
          );
          if (seg.text.trim().isEmpty) continue;
          // Each part keeps only lines that begin inside it, so a line on
          // the border is neither lost nor written twice.
          if (windows.length > 1 &&
              (start < w.$1 - 2 || (!last && start >= w.$2))) {
            continue;
          }
          if (i > 0 && start <= before) continue;
          out.add(seg);
        }
      }
      if (windows.length > 1 && i < windows.length - 1) {
        onJob?.call(
          GeminiProgress(
            parts: windows.length,
            done: i + 1,
            segments: out,
          ).encode(),
        );
      }
    }
    onJob?.call(null);
    return out;
  }
}

/// The parts of a long recording Gemini has already transcribed, saved
/// with the meeting so a run that was cut off goes on from there.
class GeminiProgress {
  GeminiProgress({
    required this.parts,
    required this.done,
    required this.segments,
  });

  final int parts;
  final int done;
  final List<Segment> segments;

  String encode() => jsonEncode({
    'gemini_parts': parts,
    'done': done,
    'segments': [for (final s in segments) s.toJson()],
  });

  /// The saved progress in [job], if it belongs to a recording split into
  /// [parts] parts; null otherwise.
  static GeminiProgress? parse(String? job, int parts) {
    if (job == null || !job.startsWith('{')) return null;
    try {
      final j = jsonDecode(job) as Map<String, dynamic>;
      if (j['gemini_parts'] != parts) return null;
      final done = (j['done'] as num).toInt();
      if (done <= 0 || done >= parts) return null;
      return GeminiProgress(
        parts: parts,
        done: done,
        segments: [
          for (final e in j['segments'] as List)
            Segment.fromJson(e as Map<String, dynamic>),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// A long recording is transcribed by Gemini in parts of about
/// [part] seconds, so no answer is cut off by the output limit. Recordings
/// up to [single] seconds, or of unknown length, go in one request.
List<(double, double)> geminiWindows(
  double total, {
  double part = 1800,
  double single = 2400,
}) {
  if (total <= single) return [(0, total)];
  final out = <(double, double)>[];
  for (var a = 0.0; a < total; a += part) {
    out.add((a, a + part > total ? total : a + part));
  }
  // A short last part joins the one before it.
  if (out.length > 1 && out.last.$2 - out.last.$1 < part / 6) {
    final tail = out.removeLast();
    out[out.length - 1] = (out.last.$1, tail.$2);
  }
  return out;
}

/// The first line of each speaker heard so far (A: "..."), so the next
/// part of a long recording keeps the same labels for the same voices.
String speakerSamples(List<Segment> segs, {int max = 8}) {
  final seen = <String, String>{};
  for (final s in segs) {
    if (seen.length >= max) break;
    final text = s.text.trim();
    if (text.length < 8) continue;
    seen.putIfAbsent(
      s.speaker,
      () =>
          '${s.speaker} at ${fmtTime(s.start)}: "${text.length > 80 ? '${text.substring(0, 80)}…' : text}"',
    );
  }
  return seen.values.join('\n');
}

/// What Gemini is asked to do for one request; [window] limits it to one
/// part of a long recording.
String geminiSttPrompt(
  String language,
  List<String> keyterms, {
  (double, double)? window,
  String speakers = '',
}) {
  final spokenLang = languageOf(language);
  final mix = mixParts(language);
  const only =
      ' No other language is spoken, apart from names and borrowed words: when speech is too unclear to make out, leave it out instead of writing it in another language.';
  final lang = spokenLang != null
      ? 'The meeting is in ${spokenLang.spoken}.${spokenLang.sttNote}$only'
      : mix.isNotEmpty
      ? 'The meeting mixes ${spokenList(mix)}; speakers switch between them, even inside one sentence. Write each word in the language it is spoken in.$only'
            '${mix.map((c) => languageOf(c)!.sttNote).join()}'
      : 'Detect the languages actually spoken; speakers may switch language, even inside one sentence.';
  final vocab = keyterms.isEmpty
      ? ''
      : '\nThese names and terms may occur; when you hear them, write them exactly like this: ${keyterms.join(', ')}. Do not add them if they are not spoken.';
  final part = window == null
      ? ''
      : '\nTranscribe ONLY the part of the recording from ${fmtTime(window.$1)} to ${fmtTime(window.$2)}. '
            'Give every time measured from the start of the whole recording, not from the start of this part.';
  final known = speakers.isEmpty
      ? ''
      : '\nSpeakers already heard earlier in the recording (use the same label for the same voice; use a new letter only for a new voice):\n$speakers';
  return '''
Transcribe this meeting recording verbatim, in the language actually spoken (do not translate). $lang$vocab$part
Separate speakers. Label them A, B, C... in order of first appearance and keep each label consistent for the same voice.$known
Start a new segment whenever the speaker changes or after about 30 seconds.
Return only JSON: {"segments":[{"speaker":"A","start":"MM:SS","end":"MM:SS","text":"..."}]}
Use HH:MM:SS for times past one hour. Skip silence and music. Do not summarize.
Write only words a person clearly says in the recording. Never guess, complete or invent words, and never describe the recording (for example that someone is testing a microphone). Background noise, breathing, clicks and hum are not speech. If nobody speaks, return {"segments":[]}.''';
}

/// Words AssemblyAI was least sure of in one utterance (confidence below
/// [threshold]), at most [max], in spoken order.
List<String> unsureWords(Object? words, {double threshold = 0.5, int max = 6}) {
  final out = <String>[];
  for (final w in (words is List ? words : const [])) {
    if (w is! Map) continue;
    final c = (w['confidence'] as num?)?.toDouble();
    final text = '${w['text'] ?? ''}'.trim();
    if (c != null && c < threshold && text.isNotEmpty && !out.contains(text)) {
      out.add(text);
      if (out.length >= max) break;
    }
  }
  return out;
}
