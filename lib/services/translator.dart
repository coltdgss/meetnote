/// Live translation of what is said, on the device itself unless the user
/// chose an online AI (ai_translator.dart). On the device, nothing said
/// leaves it and it costs nothing; the models are downloaded once. A phone
/// uses Google ML Kit (android/.../Translate.kt), a Windows PC the larger
/// and better Hy-MT3 (pc_translator.dart).
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../platform.dart';
import 'pc_translator.dart';

/// What the translation needs from the device; replaced in tests.
abstract class TranslateEngine {
  static TranslateEngine instance = device;

  /// The one that translates on this device.
  static TranslateEngine device = Platform.isWindows
      ? PcTranslator()
      : MlKitEngine();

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

  /// Whether Google translates: its badge and notice are then shown.
  bool get byGoogle => true;

  /// Whether an online AI translates: what is said is sent to it.
  bool get byAi => false;

  /// Whether live transcription translates by itself while it hears; this
  /// engine then only does what is left.
  bool get streams => false;

  /// Whether it translates only while it hears: what is left is for the
  /// device's own engine, and nothing for an AI.
  bool get onlyStreams => false;

  /// Whether the model on a PC translates.
  bool get onThisPc => !byGoogle && !byAi;

  /// Whether it needs models on the device.
  bool get needsPacks => true;

  /// Whether one download serves every language.
  bool get onePack => false;

  /// About what the packs of [langs] languages take to download, in MB.
  int packMb(int langs) => langs * translateModelMb;

  /// 0 to 1 while a pack downloads, for engines that can tell.
  ValueListenable<double?>? get progress => null;

  /// Stops the download going on, where [progress] is known.
  void cancelDownload() {}

  /// Whether [translateIn] uses the terms and the lines before.
  bool get understands => false;

  /// Translates [text] with the fixed translations [words] (term in [from],
  /// term in [to]) and what was said just [before] it, which tells who or
  /// what is meant.
  Future<String> translateIn(
    String text,
    String from,
    String to, {
    List<(String, String)> words = const [],
    List<String> before = const [],
  }) => translate(text, from, to);

  /// Loads what the first line needs, so it does not wait for it.
  Future<void> prepare() async {}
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
