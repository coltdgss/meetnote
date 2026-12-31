import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'net.dart';

import 'store.dart';
import 'i18n.dart';

const _rel = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/';

/// A model the app downloads only when the user wants it. All are
/// licensed for commercial use (see MODEL_REGISTRY).
class Pack {
  const Pack({
    required this.id,
    required this.url,
    required this.bytes,
    required this.sha256,
    required this.license,
    this.dir = '',
    this.languages = const [],
  });

  final String id;
  /// Shown in the display language.
  String get title => t('pack.$id.title');
  String get about => t('pack.$id.about');
  final String url;
  final int bytes;
  final String sha256;
  final String license;

  /// Folder inside the archive; empty for a single file.
  final String dir;

  /// Language codes this pack transcribes.
  final List<String> languages;

  bool get isArchive => url.endsWith('.tar.bz2');
  String get fileName => url.split('/').last;

  /// The release date in the file name (e.g. 2025-04-20), or ''.
  String get version =>
      RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(fileName)?.group(0) ?? '';
}

const dolphinLangs = [
  'zh', 'ja', 'th', 'ru', 'ko', 'id', 'vi', 'hi', 'ur', 'ms', 'uz', 'ar', //
  'fa', 'bn', 'ta', 'te', 'my', 'fil', 'ne', 'km', 'lo', 'si', 'jv', 'su',
  'mr', 'gu', 'pa', 'or', 'kk', 'ky', 'tg', 'az', 'mn', 'ps', 'ug',
];

const qwenLangs = [
  'zh', 'en', 'yue', 'ar', 'de', 'fr', 'es', 'pt', 'id', 'it', 'ko', 'ru', //
  'th', 'vi', 'ja', 'tr', 'hi', 'ms', 'nl', 'sv', 'da', 'fi', 'pl', 'cs',
  'fil', 'fa', 'el', 'hu', 'mk', 'ro',
];

const packSpeaker = Pack(
  id: 'speaker',
  url: '${_rel}speaker-recongition-models/'
      '3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx',
  bytes: 28281165,
  sha256: '53cab20ba8f2eb2f6e2d89ecc18e88ef3222169b61b4419cbc13666744a4574b',
  license: 'Apache-2.0',
);

const packVi = Pack(
  id: 'vi',
  url: '${_rel}asr-models/sherpa-onnx-zipformer-vi-int8-2025-04-20.tar.bz2',
  bytes: 60181038,
  sha256: '48d0fdc9b3515eb9b00c4dfec2883207ee5ebe5c95b1959e7afce87fc3391938',
  license: 'Apache-2.0',
  dir: 'sherpa-onnx-zipformer-vi-int8-2025-04-20',
  languages: ['vi'],
);

const packDolphin = Pack(
  id: 'dolphin',
  url: '${_rel}asr-models/'
      'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02.tar.bz2',
  bytes: 80671385,
  sha256: '6f23da2303c3c2e5fa6445c450fa2a7133cd57e3da070ae5f97ab9e0dfbb4a54',
  license: 'Apache-2.0',
  dir: 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02',
  languages: dolphinLangs,
);

const packQwen = Pack(
  id: 'qwen',
  url: '${_rel}asr-models/sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25.tar.bz2',
  bytes: 878702423,
  sha256: '393f8a14e2f5fb96746aaab342997a40641001fbd5bf9592a080a8329178ee96',
  license: 'Apache-2.0',
  dir: 'sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25',
  languages: qwenLangs,
);

const allPacks = [packSpeaker, packVi, packDolphin, packQwen];

class Packs {
  static String root() => Store.i.packsDir;

  static String path(Pack p) =>
      p.isArchive ? '${root()}/${p.id}/${p.dir}' : '${root()}/${p.id}/${p.fileName}';

  /// The version this app knows is on the phone, and complete.
  static bool installed(Pack p) {
    if (p.isArchive) {
      return _marker(p)?['sha256'] == p.sha256 &&
          Directory(path(p)).existsSync();
    }
    return File(path(p)).existsSync();
  }

  /// An older version is on the phone: the app has a newer one to offer.
  /// Packs only change with an app update, never by themselves.
  static bool outdated(Pack p) {
    if (installed(p)) return false;
    final dir = Directory('${root()}/${p.id}');
    if (!dir.existsSync()) return false;
    return dir.listSync().any((e) => !e.path.endsWith('.part'));
  }

  /// When the pack was put on this phone, if known.
  static DateTime? installedAt(Pack p) {
    final s = _marker(p)?['installed'];
    if (s is String) return DateTime.tryParse(s);
    if (installed(p)) return File(path(p)).lastModifiedSync();
    return null;
  }

  static Map<String, dynamic>? _marker(Pack p) {
    final f = File('${root()}/${p.id}/.ok');
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  static int sizeOnDisk(Pack p) => Store.dirBytes('${root()}/${p.id}');

  /// The VAD model ships inside the app; copies it out once.
  static Future<String> vadModel() async {
    final f = File('${root()}/silero_vad.onnx');
    if (!await f.exists()) {
      await f.parent.create(recursive: true);
      final data = await rootBundle.load('assets/models/silero_vad.onnx');
      await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    return f.path;
  }

  /// The noise-removal model (GTCRN, MIT licence, 0.5 MB), shipped with the
  /// app and copied out once.
  static Future<String> denoiseModel() async {
    final f = File('${root()}/gtcrn_simple.onnx');
    if (!await f.exists()) {
      await f.parent.create(recursive: true);
      final data = await rootBundle.load('assets/models/gtcrn_simple.onnx');
      await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }
    return f.path;
  }

  /// Downloads, checks the sha256 and unpacks [p]. [onProgress] gets 0..1.
  static Future<void> install(
    Pack p, {
    void Function(double)? onProgress,
    bool Function()? cancelled,
  }) async {
    final dir = Directory('${root()}/${p.id}');
    await dir.create(recursive: true);
    final dl = File('${dir.path}/${p.fileName}.part');
    final client = Net.client();
    try {
      final res = await Net.open(client, p.url);
      if (res.statusCode != 200) {
        throw HttpException(t('packs.http_error', {'code': res.statusCode}));
      }
      final sink = dl.openWrite();
      final hashOut = _DigestSink();
      final hasher = sha256.startChunkedConversion(hashOut);
      var got = 0;
      try {
        await for (final chunk in res.stream) {
          if (cancelled?.call() == true) throw const _Cancelled();
          sink.add(chunk);
          hasher.add(chunk);
          got += chunk.length;
          onProgress?.call(got / p.bytes * (p.isArchive ? 0.8 : 1));
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      if (hashOut.value.toString() != p.sha256) {
        await dl.delete();
        throw FormatException(
          t('packs.bad_checksum'),
        );
      }
    } on _Cancelled {
      if (await dl.exists()) await dl.delete();
      rethrow;
    } finally {
      client.close();
    }
    if (!p.isArchive) {
      await dl.rename(path(p));
      await _dropOld(p);
      onProgress?.call(1);
      return;
    }
    final archive = '${dir.path}/${p.fileName}';
    await dl.rename(archive);
    final out = dir.path;
    await Isolate.run(() async {
      await extractFileToDisk(archive, out, verify: true);
    });
    await File(archive).delete();
    final tests = Directory('${path(p)}/test_wavs');
    if (await tests.exists()) await tests.delete(recursive: true);
    await File('${dir.path}/.ok').writeAsString(jsonEncode({
      'sha256': p.sha256,
      'installed': DateTime.now().toIso8601String(),
    }));
    await _dropOld(p);
    onProgress?.call(1);
  }

  /// After an update, removes the files of the version it replaced.
  static Future<void> _dropOld(Pack p) async {
    final keep = path(p);
    for (final e in Directory('${root()}/${p.id}').listSync()) {
      final name = e.path.split('/').last;
      if (e.path == keep || name == '.ok' || name.endsWith('.part')) continue;
      await e.delete(recursive: true);
    }
  }

  static Future<void> remove(Pack p) async {
    final dir = Directory('${root()}/${p.id}');
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
  @override
  String toString() => t('packs.cancelled');
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// A cancel exception callers can check for.
bool isCancel(Object e) => e is _Cancelled;

@visibleForTesting
String packUrl(Pack p) => p.url;
