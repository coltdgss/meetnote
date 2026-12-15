import 'package:flutter/services.dart';

/// Calls into the app's own Android code (MainActivity.kt).
class Native {
  static const _ch = MethodChannel('meetnote_lite/native');
  static const _rec = EventChannel('meetnote_lite/recorder');

  /// What the phone's microphones and chips can do (see DeviceAudio.kt).
  /// Null where it can't be asked.
  static Future<Map<String, dynamic>?> deviceAudio() async {
    try {
      return await _ch.invokeMapMethod<String, dynamic>('deviceAudio');
    } catch (_) {
      return null;
    }
  }

  /// Events from the app's own recorder: level, gap and error maps.
  static Stream<Map<String, dynamic>> recorderEvents() => _rec
      .receiveBroadcastStream()
      .map((e) => (e as Map).cast<String, dynamic>());

  /// Starts the app's own recorder writing parts after [partIndex] into
  /// [dir]. Returns the source the phone used, or null if it won't record.
  static Future<int?> recStart({
    required String dir,
    required int partIndex,
    required int partSeconds,
    required int source,
    bool noiseSuppressor = false,
    bool autoGain = false,
    bool external = false,
  }) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('recStart', {
        'dir': dir,
        'partIndex': partIndex,
        'partSeconds': partSeconds,
        'source': source,
        'noiseSuppressor': noiseSuppressor,
        'autoGain': autoGain,
        'external': external,
      });
      return (r?['source'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  static Future<void> recPause() => _ch.invokeMethod('recPause');
  static Future<void> recResume() => _ch.invokeMethod('recResume');

  /// Stops and returns the seconds written, or -1 when nothing was running.
  static Future<double> recStop() async {
    try {
      return (await _ch.invokeMethod<num>('recStop'))?.toDouble() ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// The phone is on Wi-Fi or another connection not charged by the amount.
  static Future<bool> unmetered() async {
    try {
      return await _ch.invokeMethod<bool>('unmetered') ?? false;
    } catch (_) {
      return false;
    }
  }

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
  /// [bias] is the user's word list, passed as a hint (Android 13+); the
  /// phone's recogniser may or may not use it.
  static Future<String> osTranscribe(
    Uint8List pcm,
    String locale, {
    List<String> bias = const [],
  }) async {
    final r = await _ch.invokeMethod<String>('osTranscribe', {
      'pcm': pcm,
      'locale': locale,
      'bias': bias,
    });
    return r ?? '';
  }

  /// Opens the phone's voice input settings, where its offline speech
  /// languages are managed. False when the phone has no such screen.
  static Future<bool> openVoiceSettings() async {
    try {
      return await _ch.invokeMethod<bool>('openVoiceSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the store page of the phone's speech service, where its updates
  /// are installed. The user decides there; the app installs nothing.
  static Future<bool> openSpeechServiceStore() async {
    try {
      return await _ch.invokeMethod<bool>('openSpeechServiceStore') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the user's own mail app with a new message to [to] already
  /// filled in. The app sends nothing: the user presses Send in their mail
  /// app. False when there is no mail app.
  static Future<bool> emailReport(
    String to,
    String subject,
    String body,
  ) async {
    try {
      return await _ch.invokeMethod<bool>('emailReport', {
            'to': to,
            'subject': subject,
            'body': body,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Writes the Markdown report to a PDF at [path] with the phone's own text
  /// engine and fonts, which shape every script the phone can show. False
  /// where that fails or there is no such engine (not Android).
  static Future<bool> markdownPdf(
    String markdown, {
    required String path,
    bool preferJapanese = false,
  }) async {
    try {
      return await _ch.invokeMethod<bool>('markdownPdf', {
            'markdown': markdown,
            'path': path,
            'preferJapanese': preferJapanese,
          }) ??
          false;
    } catch (_) {
      return false;
    }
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
