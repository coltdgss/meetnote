/// Live translation of what is said, on the phone itself, with Google
/// ML Kit (android/.../Translate.kt). Nothing said leaves the phone and it
/// costs nothing; the language models are downloaded once.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform.dart';

/// What the translation needs from the device; replaced in tests.
abstract class TranslateEngine {
  static TranslateEngine instance = MlKitEngine();

  /// Whether this device can translate by itself.
  bool get available;

  /// Languages whose model is on the device.
  Future<Set<String>> models();
  Future<void> download(String lang);
  Future<void> delete(String lang);

  /// How likely [text] is in each language, best guesses only.
  Future<Map<String, double>> identify(String text);
  Future<String> translate(String text, String from, String to);

  /// Frees memory once nothing is translated any more.
  Future<void> close();
}

/// About what one language model takes, for "downloads about ... MB".
const translateModelMb = 50;

class MlKitEngine extends TranslateEngine {
  static const _channel = MethodChannel('meetnote/translate');

  @override
  bool get available => isAndroid;

  @override
  Future<Set<String>> models() async => {
    // English is part of ML Kit and always there.
    'en',
    for (final l in await _channel.invokeListMethod<String>('models') ?? []) l,
  };

  @override
  Future<void> download(String lang) =>
      _channel.invokeMethod('download', {'lang': lang});

  @override
  Future<void> delete(String lang) =>
      _channel.invokeMethod('delete', {'lang': lang});

  @override
  Future<Map<String, double>> identify(String text) async =>
      await _channel.invokeMapMethod<String, double>('identify', {
        'text': text,
      }) ??
      {};

  @override
  Future<String> translate(String text, String from, String to) async =>
      await _channel.invokeMethod<String>('translate', {
        'text': text,
        'from': from,
        'to': to,
      }) ??
      '';

  @override
  Future<void> close() async {
    try {
      await _channel.invokeMethod('close');
    } catch (e) {
      debugPrint('translate close failed: $e');
    }
  }
}
