/// Cohere Transcribe 2.0 Nano, run on the device.
///
/// sherpa-onnx 2.0.4 cannot run this model yet, so it is run here on the
/// ONNX Runtime that sherpa-onnx already brings along (onnxruntime.dll next
/// to the app). Once a sherpa-onnx release knows it, this file can go.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// Languages the model was trained on.
const nanoLanguages = [
  'vi', 'ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', 'fr', 'it', 'nl', 'pl', //
  'ar',
];

const _bins = 128;
const _hop = 160;
const _fft = 512;

/// Length of a Hann window centred in the [_fft] samples of a frame.
const _window = 400;

/// Decoder memory: layers, heads, tokens and width.
const _cache = [4, 1, 4, 1024, 128];

/// Sounds as the model takes them: [_bins] rows of log-mel energy, one
/// column each 10 ms, every row brought to mean 0 and deviation 1.
@visibleForTesting
Float32List nanoMel(Float32List x) {
  final frames = x.length ~/ _hop;
  final out = Float32List(frames * _bins);
  if (frames < 2) return out;
  // Pre-emphasis, with half a frame of silence at both ends.
  final y = Float64List(x.length + _fft);
  y[_fft ~/ 2] = x[0];
  for (var i = 1; i < x.length; i++) {
    y[_fft ~/ 2 + i] = x[i] - .97 * x[i - 1];
  }
  final re = Float64List(_fft), im = Float64List(_fft);
  final power = Float64List(_fft ~/ 2 + 1);
  for (var f = 0; f < frames; f++) {
    for (var i = 0; i < _fft; i++) {
      re[i] = y[f * _hop + i] * _hann[i];
      im[i] = 0;
    }
    _transform(re, im);
    for (var i = 0; i < power.length; i++) {
      power[i] = re[i] * re[i] + im[i] * im[i];
    }
    for (var b = 0; b < _bins; b++) {
      final (from, weights) = _mel[b];
      var sum = 0.0;
      for (var i = 0; i < weights.length; i++) {
        sum += power[from + i] * weights[i];
      }
      out[b * frames + f] = math.log(sum + math.pow(2, -24));
    }
  }
  for (var b = 0; b < _bins; b++) {
    final row = Float32List.sublistView(out, b * frames, (b + 1) * frames);
    final mean = row.fold(0.0, (a, v) => a + v) / frames;
    final spread = math.sqrt(
      row.fold(0.0, (a, v) => a + (v - mean) * (v - mean)) / (frames - 1),
    );
    for (var f = 0; f < frames; f++) {
      row[f] = (row[f] - mean) / (spread + 1e-5);
    }
  }
  return out;
}

final Float64List _hann = () {
  final w = Float64List(_fft);
  const before = (_fft - _window) ~/ 2;
  for (var i = 0; i < _window; i++) {
    w[before + i] = .5 - .5 * math.cos(2 * math.pi * i / (_window - 1));
  }
  return w;
}();

/// For each mel band (Slaney's scale): the first frequency it takes in, and
/// the weights from there on.
final List<(int, Float64List)> _mel = () {
  final step = math.log(6.4) / 27;
  double toHz(double m) =>
      m >= 15 ? 1000 * math.exp(step * (m - 15)) : m * 200 / 3;
  final top = 15 + math.log(8) / step;
  final edge = [
    for (var i = 0; i < _bins + 2; i++) toHz(top * i / (_bins + 1)),
  ];
  return [
    for (var b = 0; b < _bins; b++)
      () {
        final (lo, mid, hi) = (edge[b], edge[b + 1], edge[b + 2]);
        final all = [
          for (var i = 0; i <= _fft ~/ 2; i++)
            () {
              final hz = i * 16000 / _fft;
              final up = (hz - lo) / (mid - lo), down = (hi - hz) / (hi - mid);
              return math.max(0.0, math.min(up, down)) * 2 / (hi - lo);
            }(),
        ];
        final from = all.indexWhere((w) => w > 0);
        if (from < 0) return (0, Float64List(0));
        return (
          from,
          Float64List.fromList(
            all.sublist(from, all.lastIndexWhere((w) => w > 0) + 1),
          ),
        );
      }(),
  ];
}();

final List<(double, double)> _turns = [
  for (var i = 0; i < _fft ~/ 2; i++)
    (math.cos(2 * math.pi * i / _fft), -math.sin(2 * math.pi * i / _fft)),
];

/// Fourier transform of [_fft] samples, in place.
void _transform(Float64List re, Float64List im) {
  for (var i = 1, j = 0; i < _fft; i++) {
    var bit = _fft >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final r = re[i], m = im[i];
      re[i] = re[j];
      im[i] = im[j];
      re[j] = r;
      im[j] = m;
    }
  }
  for (var size = 2; size <= _fft; size <<= 1) {
    final half = size >> 1, stride = _fft ~/ size;
    for (var a = 0; a < _fft; a += size) {
      for (var k = 0; k < half; k++) {
        final (c, s) = _turns[k * stride];
        final p = a + k, q = p + half;
        final r = re[q] * c - im[q] * s, m = re[q] * s + im[q] * c;
        re[q] = re[p] - r;
        im[q] = im[p] - m;
        re[p] += r;
        im[p] += m;
      }
    }
  }
}

/// Words of the token [pieces]: parts of words, single bytes (`<0xE1>`) of
/// rarer characters, and marks that are not text.
@visibleForTesting
String nanoText(Iterable<String> pieces) {
  final bytes = BytesBuilder();
  for (final p in pieces) {
    if (_byte.firstMatch(p) case final m?) {
      bytes.addByte(int.parse(m[1]!, radix: 16));
    } else if (!(p.startsWith('<|') && p.endsWith('|>'))) {
      bytes.add(utf8.encode(p.replaceAll('▁', ' ')));
    }
  }
  return utf8.decode(bytes.takeBytes(), allowMalformed: true).trim();
}

final _byte = RegExp(r'^<0x([0-9A-Fa-f]{2})>$');

/// The model, loaded. Call [free] when done.
class CohereNano {
  /// [language] is a language code, or null to let the model hear which one
  /// it is, also when it changes within a sentence.
  CohereNano({
    required String encoder,
    required String decoder,
    required String tokens,
    this.language,
    int? threads,
  }) : _ort = _Ort.open() {
    for (final line in File(tokens).readAsLinesSync()) {
      final at = line.lastIndexOf(' ');
      if (at < 0) continue;
      final id = int.parse(line.substring(at + 1));
      _ids[line.substring(0, at)] = id;
      _pieces[id] = line.substring(0, at);
    }
    // Half the processor: a call or a browser runs next to the meeting.
    final n = threads ?? (Platform.numberOfProcessors ~/ 2).clamp(2, 4);
    try {
      _encoder = _ort.session(encoder, n);
      _decoder = _ort.session(decoder, n);
    } catch (_) {
      free();
      rethrow;
    }
  }

  final String? language;
  final _Ort _ort;
  Pointer<Void> _encoder = nullptr;
  Pointer<Void> _decoder = nullptr;
  final _ids = <String, int>{};
  final _pieces = <int, String>{};

  /// Throws when the ONNX Runtime shipped with the app cannot be used.
  @visibleForTesting
  static void checkRuntime() => _Ort.open();

  /// What is said in [samples] (16 kHz, up to about 30 s), and how sure the
  /// model is of it (0-1). Empty for silence and noise.
  ({String text, double sure}) hear(Float32List samples) {
    const nothing = (text: '', sure: 0.0);
    final frames = samples.length ~/ _hop;
    if (frames < 10) return nothing;
    final prompt = [
      '▁',
      '<|startofcontext|>',
      '<|startoftranscript|>',
      '<|pnc|>',
      '<|verbatim|>',
      language == null ? '<|unklang|>' : '<|$language|>',
    ];
    final end = _ids['<|endoftext|>']!;
    final out = <int>[];
    var doubt = 0.0;
    using((arena) {
      final mel = _ort.floats(arena, nanoMel(samples), [1, _bins, frames]);
      var kept = <Pointer<Void>>[mel];
      var sound = <Pointer<Void>>[];
      try {
        sound = _ort.run(
          _encoder,
          {'mel': mel},
          const ['n_layer_cross_k', 'n_layer_cross_v'],
        );
        final size = _cache.reduce((a, b) => a * b);
        kept.addAll([
          for (var i = 0; i < 2; i++)
            _ort.floats(arena, Float32List(size), _cache),
        ]);
        var memory = kept.sublist(1);
        var said = [for (final p in prompt) _ids[p]!];
        var at = 0;
        // People say fewer than 14 pieces a second; more is a loop.
        final most = math.min(
          _cache[3] - prompt.length - 1,
          samples.length * 14 ~/ 16000 + 20,
        );
        while (out.length < most) {
          final step = <Pointer<Void>>[
            _ort.ints(arena, said, [1, said.length]),
            _ort.ints(arena, [at], const []),
          ];
          final List<Pointer<Void>> next;
          try {
            next = _ort.run(
              _decoder,
              {
                'tokens': step[0],
                'in_n_layer_self_k_cache': memory[0],
                'in_n_layer_self_v_cache': memory[1],
                'n_layer_cross_k': sound[0],
                'n_layer_cross_v': sound[1],
                'offset': step[1],
              },
              const [
                'logits',
                'out_n_layer_self_k_cache',
                'out_n_layer_self_v_cache',
              ],
            );
          } finally {
            step.forEach(_ort.freeValue);
          }
          memory.forEach(_ort.freeValue);
          kept = [mel, next[1], next[2]];
          memory = kept.sublist(1);
          final (best, chance) = _likeliest(_ort.lastRow(next[0]));
          _ort.freeValue(next[0]);
          if (best == end) break;
          doubt += chance;
          out.add(best);
          at += said.length;
          said = [best];
        }
      } finally {
        kept.forEach(_ort.freeValue);
        sound.forEach(_ort.freeValue);
      }
    });
    if (out.isEmpty) return nothing;
    return (
      text: nanoText([for (final i in out) _pieces[i] ?? '']),
      sure: math.exp(doubt / out.length),
    );
  }

  /// The best of [scores] and the logarithm of its probability.
  static (int, double) _likeliest(Float32List scores) {
    var best = 0;
    for (var i = 1; i < scores.length; i++) {
      if (scores[i] > scores[best]) best = i;
    }
    var sum = 0.0;
    for (final s in scores) {
      sum += math.exp(s - scores[best]);
    }
    return (best, -math.log(sum));
  }

  void free() {
    _ort.freeSession(_encoder);
    _ort.freeSession(_decoder);
    _encoder = _decoder = nullptr;
  }
}

typedef _Status = Pointer<Void>;
typedef _P = Pointer<Void>;

/// The few calls of ONNX Runtime's C interface needed here. It is a table
/// of functions whose order never changes between versions; the numbers
/// below are places in that table (onnxruntime_c_api.h).
class _Ort {
  _Ort._(this._api);

  static _Ort? _open;

  static _Ort open() => _open ??= () {
    final lib = DynamicLibrary.open(switch (Platform.operatingSystem) {
      'windows' => 'onnxruntime.dll',
      'macos' => 'libonnxruntime.dylib',
      _ => 'libonnxruntime.so',
    });
    final base = lib
        .lookupFunction<Pointer<_P> Function(), Pointer<_P> Function()>(
          'OrtGetApiBase',
        )();
    final api = base[0]
        .cast<NativeFunction<Pointer<_P> Function(Uint32)>>()
        .asFunction<Pointer<_P> Function(int)>()(_version);
    if (api == nullptr) throw StateError('ONNX Runtime is too old');
    return _Ort._(api).._start();
  }();

  /// Interface version asked for: what is used here is far older, and any
  /// newer runtime still offers it.
  static const _version = 17;

  final Pointer<_P> _api;
  late final Pointer<Void> _env;
  late final Pointer<Void> _memory;

  Pointer<NativeFunction<T>> _at<T extends Function>(int i) => _api[i].cast();

  late final _message = _at<Pointer<Utf8> Function(_Status)>(2)
      .asFunction<Pointer<Utf8> Function(_Status)>();
  late final _createSession = _at<_Status Function(_P, _P, _P, Pointer<_P>)>(7)
      .asFunction<_Status Function(_P, _P, _P, Pointer<_P>)>();
  late final _run =
      _at<
            _Status Function(
              _P,
              _P,
              Pointer<Pointer<Utf8>>,
              Pointer<_P>,
              Size,
              Pointer<Pointer<Utf8>>,
              Size,
              Pointer<_P>,
            )
          >(9)
          .asFunction<
            _Status Function(
              _P,
              _P,
              Pointer<Pointer<Utf8>>,
              Pointer<_P>,
              int,
              Pointer<Pointer<Utf8>>,
              int,
              Pointer<_P>,
            )
          >();
  late final _createOptions = _at<_Status Function(Pointer<_P>)>(10)
      .asFunction<_Status Function(Pointer<_P>)>();
  late final _noMemoryPool = _at<_Status Function(_P)>(19)
      .asFunction<_Status Function(_P)>();
  late final _setThreads = _at<_Status Function(_P, Int32)>(24)
      .asFunction<_Status Function(_P, int)>();
  late final _createTensor =
      _at<
            _Status Function(
              _P,
              _P,
              Size,
              Pointer<Int64>,
              Size,
              Int32,
              Pointer<_P>,
            )
          >(49)
          .asFunction<
            _Status Function(_P, _P, int, Pointer<Int64>, int, int, Pointer<_P>)
          >();
  late final _data = _at<_Status Function(_P, Pointer<_P>)>(51)
      .asFunction<_Status Function(_P, Pointer<_P>)>();
  late final _dimCount = _at<_Status Function(_P, Pointer<Size>)>(61)
      .asFunction<_Status Function(_P, Pointer<Size>)>();
  late final _dims = _at<_Status Function(_P, Pointer<Int64>, Size)>(62)
      .asFunction<_Status Function(_P, Pointer<Int64>, int)>();
  late final _shape = _at<_Status Function(_P, Pointer<_P>)>(65)
      .asFunction<_Status Function(_P, Pointer<_P>)>();

  void Function(_P) _release(int i) =>
      _at<Void Function(_P)>(i).asFunction<void Function(_P)>();
  late final _freeStatus = _release(93);
  late final _freeSession = _release(95);
  late final _freeValue = _release(96);
  late final _freeShape = _release(99);
  late final _freeOptions = _release(100);

  void _start() => using((a) {
    final out = a<_P>();
    _check(
      _at<_Status Function(Int32, Pointer<Utf8>, Pointer<_P>)>(3)
          .asFunction<_Status Function(int, Pointer<Utf8>, Pointer<_P>)>()(
        _warnings,
        'meetnote'.toNativeUtf8(allocator: a),
        out,
      ),
    );
    _env = out.value;
    _check(
      _at<_Status Function(Int32, Int32, Pointer<_P>)>(69)
          .asFunction<_Status Function(int, int, Pointer<_P>)>()(0, 0, out),
    );
    _memory = out.value;
  });

  /// Log warnings and worse.
  static const _warnings = 2;

  void _check(_Status s) {
    if (s == nullptr) return;
    final text = _message(s).toDartString();
    _freeStatus(s);
    throw StateError('ONNX Runtime: $text');
  }

  Pointer<Void> session(String path, int threads) => using((a) {
    final out = a<_P>();
    _check(_createOptions(out));
    final options = out.value;
    try {
      _check(_setThreads(options, threads));
      // Without the runtime's own memory pool: it kept 0.2 GB for itself,
      // and speed is the same.
      _check(_noMemoryPool(options));
      // Paths are in UTF-16 on Windows, UTF-8 elsewhere.
      final p = Platform.isWindows
          ? path.toNativeUtf16(allocator: a).cast<Void>()
          : path.toNativeUtf8(allocator: a).cast<Void>();
      _check(_createSession(_env, p, options, out));
      return out.value;
    } finally {
      _freeOptions(options);
    }
  });

  void freeSession(Pointer<Void> s) {
    if (s != nullptr) _freeSession(s);
  }

  void freeValue(Pointer<Void> v) {
    if (v != nullptr) _freeValue(v);
  }

  /// A tensor over memory of [a], which must outlive it.
  Pointer<Void> _tensor(
    Arena a,
    Pointer<Void> data,
    int bytes,
    List<int> shape,
    int type,
  ) {
    final dims = a<Int64>(math.max(1, shape.length));
    for (var i = 0; i < shape.length; i++) {
      dims[i] = shape[i];
    }
    final out = a<_P>();
    _check(_createTensor(_memory, data, bytes, dims, shape.length, type, out));
    return out.value;
  }

  Pointer<Void> floats(Arena a, Float32List x, List<int> shape) {
    final p = a<Float>(x.length)..asTypedList(x.length).setAll(0, x);
    return _tensor(a, p.cast(), x.length * 4, shape, 1);
  }

  Pointer<Void> ints(Arena a, List<int> x, List<int> shape) {
    final p = a<Int64>(x.length)..asTypedList(x.length).setAll(0, x);
    return _tensor(a, p.cast(), x.length * 8, shape, 7);
  }

  /// Runs [session]; the results are freed by the caller.
  List<Pointer<Void>> run(
    Pointer<Void> session,
    Map<String, Pointer<Void>> inputs,
    List<String> outputs,
  ) => using((a) {
    Pointer<Pointer<Utf8>> names(Iterable<String> all) {
      final p = a<Pointer<Utf8>>(all.length);
      for (final (i, n) in all.indexed) {
        p[i] = n.toNativeUtf8(allocator: a);
      }
      return p;
    }

    final values = a<_P>(inputs.length);
    for (final (i, v) in inputs.values.indexed) {
      values[i] = v;
    }
    final out = a<_P>(outputs.length);
    for (var i = 0; i < outputs.length; i++) {
      out[i] = nullptr;
    }
    _check(
      _run(
        session,
        nullptr,
        names(inputs.keys),
        values,
        inputs.length,
        names(outputs),
        outputs.length,
        out,
      ),
    );
    return [for (var i = 0; i < outputs.length; i++) out[i]];
  });

  /// The last row of a tensor of floats: the scores of the next token.
  /// Only valid until [v] is freed.
  Float32List lastRow(Pointer<Void> v) => using((a) {
    final out = a<_P>();
    _check(_shape(v, out));
    final info = out.value;
    final List<int> shape;
    try {
      final n = a<Size>();
      _check(_dimCount(info, n));
      final dims = a<Int64>(n.value);
      _check(_dims(info, dims, n.value));
      shape = [for (var i = 0; i < n.value; i++) dims[i]];
    } finally {
      _freeShape(info);
    }
    _check(_data(v, out));
    final width = shape.last;
    final rows = shape.reduce((a, b) => a * b) ~/ width;
    return (out.value.cast<Float>() + (rows - 1) * width).asTypedList(width);
  });
}
