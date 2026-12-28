/// Translation on a Windows PC: Tencent's Hy-MT3 (1.8B, 102 languages), run
/// by llama.cpp's own server next to the app (translate\llama-server.exe,
/// put there by the Windows build).
///
/// A PC has the memory for a model a phone cannot hold. This one translates
/// straight from one language to the other instead of through English, and is
/// told the glossary and what was said just before. The server only listens
/// on this computer, with a key made for each start, and ends with the app.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../languages.dart';
import 'fetch_file.dart';
import 'tell_language.dart';
import 'translator.dart';

/// The model file: this very version, checked after the download.
const pcModelUrl =
    'https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/'
    '02969629feae5b30a9c084179517a5de188f8862/Hy-MT3-1.8B-Q4_K_M.gguf';
const pcModelBytes = 1348432160;
const _modelSha256 =
    'bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942';

Future<String> _sha256Of(String path) async =>
    '${await sha256.bind(File(path).openRead()).first}';

/// What the model is asked, in the words its makers trained it on.
@visibleForTesting
String pcPrompt(
  String text,
  String to, {
  List<(String, String)> words = const [],
  List<String> before = const [],
}) {
  // The app's Chinese is the one of Taiwan.
  final lang = to == 'zh' ? 'Traditional Chinese' : languageOf(to)!.written;
  final terms = words.isEmpty
      ? ''
      : 'Reference the following translations:\n'
            '${words.map((w) => '${w.$1} translates to ${w.$2}').join('\n')}\n\n';
  if (before.isEmpty) {
    return '${terms}Translate the following text into $lang. Note that you '
        'must ONLY output the translated result without any additional '
        'explanation:\n\n$text';
  }
  return '[Background Information]\n'
      'Said just before in the same meeting:\n${before.join('\n')}\n\n'
      '${terms}Please translate the following text into $lang, taking the '
      'provided background information into consideration. Note that you must '
      'ONLY output the translated result without any additional explanation.'
      '\n\n[Source Text]\n$text';
}

final _kana = RegExp(
  r'[\p{Script=Hiragana}\p{Script=Katakana}]',
  unicode: true,
);
final _east = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);
final _letter = RegExp(r'\p{L}', unicode: true);

/// Whether [out] can be the translation of [text] into [to]: in the writing
/// of that language, and not far longer than what was said (the lines before
/// translated along with it, or a word said over and over).
@visibleForTesting
bool pcPlausible(String text, String out, String to) {
  int count(RegExp re, String s) => re.allMatches(s).length;
  final letters = count(_letter, out);
  if (letters == 0) return count(_letter, text) == 0 && out.isNotEmpty;
  const eastern = {'ja', 'zh', 'ko'};
  final east = count(_east, out);
  if (eastern.contains(to)) {
    // Names and product words may stay in Latin letters, a sentence not.
    if (east == 0 && letters > 20) return false;
    if (to == 'zh' && count(_kana, out) > 2) return false;
  } else if (east * 4 > letters) {
    return false;
  }
  // An eastern character says as much as about three letters.
  int size(String s) => count(_letter, s) + 2 * count(_east, s);
  return size(out) <= size(text) * 3 + 60;
}

class PcTranslator extends TranslateEngine {
  PcTranslator({
    @visibleForTesting String? server,
    @visibleForTesting Future<File> Function()? model,
  }) : _exe =
           server ??
           '${File(Platform.resolvedExecutable).parent.path}'
               '${Platform.pathSeparator}translate'
               '${Platform.pathSeparator}llama-server.exe',
       _model = model ?? _modelFile;

  final String _exe;
  final Future<File> Function() _model;

  static Future<File> _modelFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/translate/'
    'Hy-MT3-1.8B-Q4_K_M.gguf',
  );

  /// False in a build made without the server.
  @override
  late final bool available = File(_exe).existsSync();

  @override
  bool get byGoogle => false;
  @override
  bool get onePack => true;
  @override
  int packMb(int langs) => langs == 0 ? 0 : (pcModelBytes / 1e6).round();
  @override
  bool get understands => true;

  @override
  final ValueNotifier<double?> progress = ValueNotifier(null);
  bool _cancelled = false;

  @override
  void cancelDownload() => _cancelled = true;

  @override
  Future<Set<String>> models() async {
    final f = await _model();
    return await f.exists() && await f.length() == pcModelBytes
        ? {...meetingCodes}
        : const {'en'};
  }

  /// One file for all languages: [lang] does not matter.
  @override
  Future<void> download(String lang) async {
    final f = await _model();
    if ((await models()).length > 1) return;
    await f.parent.create(recursive: true);
    _cancelled = false;
    progress.value = 0;
    final fresh = File('${f.path}.new');
    try {
      await fetchFile(
        pcModelUrl,
        fresh,
        pcModelBytes,
        cancelled: () => _cancelled,
        progress: (x) => progress.value = x,
      );
      // Being checked: no end in sight, but it takes seconds.
      progress.value = 1;
      if (await compute(_sha256Of, fresh.path) != _modelSha256) {
        await fresh.delete();
        throw DownloadException(downloadRefused, 'other content');
      }
      await fresh.rename(f.path);
    } finally {
      progress.value = null;
    }
  }

  @override
  Future<void> delete(String lang) async {
    await close();
    final f = await _model();
    // Windows lets go of the file a moment after the server ended.
    for (var i = 0; await f.exists(); i++) {
      try {
        await f.delete();
      } on FileSystemException {
        if (i > 9) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  @override
  Future<Map<String, double>> identify(String text) async => tellLanguage(text);

  Future<_Server>? _server;

  Future<_Server> _open() {
    if (_server case final s?) return s;
    final next = _model().then((f) => _Server.start(_exe, f.path));
    _server = next;
    // One that ends or never came up is started again for the next line.
    void forget() {
      if (identical(_server, next)) _server = null;
    }

    next.then((s) => s.ended.then((_) => forget()), onError: (_) => forget());
    return next;
  }

  @override
  Future<void> prepare() async => _open();

  @override
  Future<String> translate(String text, String from, String to) =>
      translateIn(text, from, to);

  @override
  Future<String> translateIn(
    String text,
    String from,
    String to, {
    List<(String, String)> words = const [],
    List<String> before = const [],
  }) async {
    if (text.trim().isEmpty) return '';
    final server = await _open();
    Future<String> ask(List<String> before) => server.ask(
      pcPrompt(text, to, words: words, before: before),
      // Room for a long sentence, not for one that never ends.
      math.min(600, text.length * 2 + 80),
    );
    var out = await ask(before);
    if (pcPlausible(text, out, to)) return out;
    if (before.isEmpty) return '';
    out = await ask(const []);
    return pcPlausible(text, out, to) ? out : '';
  }

  @override
  Future<void> close() async {
    final s = _server;
    _server = null;
    try {
      await (await s)?.stop();
    } catch (_) {
      // It never came up.
    }
  }
}

/// llama-server, running.
class _Server {
  _Server._(this._process, this._port, this._key);

  final Process _process;
  final int _port;
  final String _key;
  final _http = HttpClient()..findProxy = ((_) => 'DIRECT');

  /// The last it wrote, to tell why it ended.
  final _said = <String>[];

  Future<int> get ended => _process.exitCode;

  static Future<_Server> start(String exe, String model) async {
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    final random = math.Random.secure();
    final key = base64Url.encode([
      for (var i = 0; i < 24; i++) random.nextInt(256),
    ]);
    // Speech recognition comes first: it cannot wait, a translation can.
    final threads = (Platform.numberOfProcessors ~/ 2).clamp(2, 6);
    final process = await Process.start(
      exe,
      [
        ...['--model', model, '--host', '127.0.0.1', '--port', '$port'],
        ...['--ctx-size', '4096', '--parallel', '1', '--threads', '$threads'],
        ...['--gpu-layers', '0', '--prio', '-1', '--jinja'],
      ],
      // Not on the command line, where other programs can read it.
      environment: {'LLAMA_API_KEY': key},
      workingDirectory: File(exe).parent.path,
    );
    _endWithApp(process.pid);
    final s = _Server._(process, port, key);
    for (final out in [process.stdout, process.stderr]) {
      out
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((l) {
            s._said.add(l);
            if (s._said.length > 20) s._said.removeAt(0);
          }, onError: (_) {});
    }
    int? code;
    unawaited(process.exitCode.then((c) => code = c));
    final clock = Stopwatch()..start();
    while (!await s._ready()) {
      if (code != null || clock.elapsed > const Duration(minutes: 2)) {
        await s.stop();
        throw StateError(
          'translation did not start (${code ?? 'no answer'}): '
          '${s._said.join('\n')}',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    debugPrint('translation ready in ${clock.elapsedMilliseconds} ms');
    return s;
  }

  Future<bool> _ready() async {
    try {
      final r = await _http
          .getUrl(Uri.parse('http://127.0.0.1:$_port/health'))
          .then((q) => q.close());
      await r.drain<void>();
      return r.statusCode == 200;
    } on IOException {
      return false;
    }
  }

  Future<String> ask(String prompt, int most) async {
    final q = await _http.postUrl(
      Uri.parse('http://127.0.0.1:$_port/v1/chat/completions'),
    );
    q.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer $_key');
    q.add(
      utf8.encode(
        jsonEncode({
          'messages': [
            {'role': 'user', 'content': prompt},
          ],
          // The likeliest words: the same line is always translated the same.
          'temperature': 0,
          'repeat_penalty': 1.05,
          'max_tokens': most,
        }),
      ),
    );
    final r = await q.close();
    final body = await utf8.decodeStream(r);
    if (r.statusCode != 200) {
      throw HttpException('translation: HTTP ${r.statusCode} $body');
    }
    final choice = ((jsonDecode(body) as Map)['choices'] as List).first as Map;
    final text = '${(choice['message'] as Map)['content'] ?? ''}'.trim();
    // Cut off in the middle: it was going round in circles.
    return choice['finish_reason'] == 'length' ? '' : text;
  }

  Future<void> stop() async {
    _process.kill();
    _http.close(force: true);
    await _process.exitCode;
  }
}

/// Lets Windows end process [pid] when the app ends in whatever way, also
/// when it crashes: 1.5 GB of memory must not stay taken.
void _endWithApp(int pid) {
  if (!Platform.isWindows) return;
  try {
    final k = DynamicLibrary.open('kernel32.dll');
    final job = _job ??= () {
      final j = k
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>),
            Pointer<Void> Function(Pointer<Void>, Pointer<Void>)
          >('CreateJobObjectW')(nullptr, nullptr);
      // JOBOBJECT_EXTENDED_LIMIT_INFORMATION with KILL_ON_JOB_CLOSE.
      using((a) {
        final info = a<Uint8>(144)..asTypedList(144).fillRange(0, 144, 0);
        (info + 16).cast<Uint32>().value = 0x2000;
        k.lookupFunction<
          Int32 Function(Pointer<Void>, Int32, Pointer<Void>, Uint32),
          int Function(Pointer<Void>, int, Pointer<Void>, int)
        >('SetInformationJobObject')(j, 9, info.cast(), 144);
      });
      return j;
    }();
    // PROCESS_SET_QUOTA | PROCESS_TERMINATE
    final p = k
        .lookupFunction<
          Pointer<Void> Function(Uint32, Int32, Uint32),
          Pointer<Void> Function(int, int, int)
        >('OpenProcess')(0x101, 0, pid);
    if (p == nullptr) return;
    k.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>),
      int Function(Pointer<Void>, Pointer<Void>)
    >('AssignProcessToJobObject')(job, p);
    k.lookupFunction<
      Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)
    >('CloseHandle')(p);
  } catch (e) {
    debugPrint('translation server not tied to the app: $e');
  }
}

Pointer<Void>? _job;
