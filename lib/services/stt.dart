import 'dart:io';

import '../models.dart';
import '../settings.dart';
import 'gemini.dart';
import 'http_util.dart';
import 'usage.dart';

/// Turns an audio file into speaker-labelled segments.
abstract class SpeechToText {
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
  });

  static SpeechToText fromSettings(Settings s) {
    final key = s.key(s.sttKey);
    if (key == null) throw ApiException('Settings', 'missing_stt_key');
    return s.effectiveStt == 'gemini'
        ? GeminiStt(key, s.geminiModel)
        : AssemblyAiStt(key);
  }
}

/// AssemblyAI: upload, submit with speaker_labels, poll until completed.
class AssemblyAiStt implements SpeechToText {
  AssemblyAiStt(this.apiKey);
  final String apiKey;
  static const _base = 'https://api.assemblyai.com';
  static const provider = 'AssemblyAI';

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
  }) async {
    final auth = {'authorization': apiKey};
    onProgress?.call('upload');
    final up = decodeJson(
      provider,
      await postFile(Uri.parse('$_base/v2/upload'), {
        ...auth,
        'content-type': 'application/octet-stream',
      }, audio),
    );
    final audioUrl = up['upload_url'] as String;

    onProgress?.call('transcribe');
    Map<String, dynamic> request(List<String> terms) => {
      'audio_url': audioUrl,
      // STT-3.7 handles Vietnamese/Japanese code switching; Universal-2 is the fallback.
      'speech_models': ['assemblyai-stt-3-7', 'universal-2'],
      'speaker_labels': true,
      'punctuate': true,
      'format_text': true,
      if (language == 'auto') 'language_detection': true,
      if (language != 'auto') 'language_code': language,
      // Names and terms the recognizer should prefer (Universal-2 takes 200).
      if (terms.isNotEmpty) 'keyterms_prompt': terms.take(200).toList(),
    };
    Map<String, dynamic> job;
    try {
      job = await postJson(
        provider,
        Uri.parse('$_base/v2/transcript'),
        auth,
        request(keyterms),
      );
    } on ApiException {
      // If the terms are refused (e.g. for a language), transcribe without them.
      if (keyterms.isEmpty) rethrow;
      job = await postJson(
        provider,
        Uri.parse('$_base/v2/transcript'),
        auth,
        request(const []),
      );
    }
    final id = job['id'] as String;

    // Long meetings take a while; give up after about 3 hours.
    for (var polls = 0; ; polls++) {
      if (polls > 2700) {
        throw ApiException(provider, 'Transcription is taking too long');
      }
      await Future.delayed(const Duration(seconds: 4));
      final t = await retryTransient(
        () => getJson(provider, Uri.parse('$_base/v2/transcript/$id'), auth),
      );
      final status = t['status'];
      if (status == 'error') {
        throw ApiException(provider, '${t['error'] ?? 'Transcription failed'}');
      }
      if (status != 'completed') continue;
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

/// Gemini: one model listens to the audio and writes a diarized transcript.
class GeminiStt implements SpeechToText {
  GeminiStt(this.apiKey, this.model);
  final String apiKey;
  final String model;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
  }) async {
    final g = GeminiClient(apiKey);
    onProgress?.call('upload');
    final file = await g.uploadFile(audio);
    onProgress?.call('transcribe');
    final lang = switch (language) {
      'vi' => 'The meeting is in Vietnamese.',
      'ja' => 'The meeting is in Japanese.',
      'en' => 'The meeting is in English.',
      _ => 'The meeting may mix Vietnamese, Japanese and English, even inside one sentence.',
    };
    final vocab = keyterms.isEmpty
        ? ''
        : '\nThese names and terms may occur; when you hear them, write them exactly like this: ${keyterms.join(', ')}. Do not add them if they are not spoken.';
    final res = await g.generateJson(
      model: model,
      parts: [
        {
          'file_data': {'mime_type': file.mimeType, 'file_uri': file.uri},
        },
        {
          'text':
              '''
Transcribe this meeting recording verbatim, in the language actually spoken (do not translate). $lang$vocab
Separate speakers. Label them A, B, C... in order of first appearance and keep each label consistent for the same voice.
Start a new segment whenever the speaker changes or after about 30 seconds.
Return only JSON: {"segments":[{"speaker":"A","start":"MM:SS","end":"MM:SS","text":"..."}]}
Use HH:MM:SS for times past one hour. Skip silence and music. Do not summarize.''',
        },
      ],
    );
    final segs = (res['segments'] as List?) ?? [];
    return segs
        .map((e) {
          final m = e as Map<String, dynamic>;
          return Segment(
            speaker: '${m['speaker'] ?? 'A'}',
            text: '${m['text'] ?? ''}',
            start: parseTime(m['start']) ?? 0,
            end: parseTime(m['end']) ?? parseTime(m['start']) ?? 0,
          );
        })
        .where((s) => s.text.trim().isNotEmpty)
        .toList();
  }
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
