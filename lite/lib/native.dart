import 'package:flutter/services.dart';

/// Calls into the app's own Android code (MainActivity.kt).
class Native {
  static const _ch = MethodChannel('meetnote_lite/native');

  /// Free bytes on the storage that holds [path].
  static Future<int> freeBytes(String path) async {
    try {
      return await _ch.invokeMethod<int>('freeBytes', {'path': path}) ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// The phone's own on-device recogniser: which languages it has installed
  /// and which it can download. Empty lists where it has none (before
  /// Android 13, or on phones without one).
  static Future<OsSpeech> osSpeech() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('osSpeech');
      if (r == null) return const OsSpeech();
      List<String> list(String k) =>
          ((r[k] as List?) ?? const []).cast<String>();
      return OsSpeech(
        available: r['available'] == true,
        installed: list('installed'),
        supported: list('supported'),
        pending: list('pending'),
      );
    } catch (_) {
      return const OsSpeech();
    }
  }

  /// Asks the phone to download its own model for [locale].
  static Future<bool> osDownload(String locale) async {
    try {
      return await _ch.invokeMethod<bool>('osDownload', {'locale': locale}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Transcribes 16 kHz mono PCM16 with the phone's on-device recogniser.
  static Future<String> osTranscribe(Uint8List pcm, String locale) async {
    final r = await _ch.invokeMethod<String>('osTranscribe', {
      'pcm': pcm,
      'locale': locale,
    });
    return r ?? '';
  }

  /// Whether the microphone is allowed, without asking.
  static Future<bool> micGranted() async {
    try {
      return await _ch.invokeMethod<bool>('micGranted') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> osRelease() async {
    try {
      await _ch.invokeMethod('osRelease');
    } catch (_) {}
  }

  /// Package names of the AI apps installed on this phone, among
  /// ChatGPT, Gemini and Claude.
  static Future<List<String>> aiApps() async {
    try {
      return (await _ch.invokeListMethod<String>('aiApps')) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Opens [package] with the file attached and [text] filled in.
  static Future<bool> shareTo(String package, String path, String text) async {
    try {
      return await _ch.invokeMethod<bool>('shareTo', {
            'package': package,
            'path': path,
            'text': text,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

class OsSpeech {
  const OsSpeech({
    this.available = false,
    this.installed = const [],
    this.supported = const [],
    this.pending = const [],
  });
  final bool available;
  final List<String> installed;
  final List<String> supported;
  final List<String> pending;

  /// Whether [locale] (e.g. vi-VN) is installed, matching on the language
  /// when the phone names it differently (vi vs vi-VN).
  bool has(String locale) => _match(installed, locale);
  bool canDownload(String locale) => _match(supported, locale);

  static bool _match(List<String> list, String locale) {
    final lang = locale.split('-').first.toLowerCase();
    return list.any((l) {
      final x = l.replaceAll('_', '-').toLowerCase();
      return x == locale.toLowerCase() || x.split('-').first == lang;
    });
  }
}

const aiAppNames = {
  'com.openai.chatgpt': 'ChatGPT',
  'com.google.android.apps.bard': 'Gemini',
  'com.anthropic.claude': 'Claude',
};
