/// The language packs of live translation: which are on the phone, and
/// getting the missing ones when the user says so. A pack is 35 to 50 MB, so
/// none is downloaded unasked.
library;

import 'package:flutter/foundation.dart';

import 'translator.dart';

class TranslatePacks extends ChangeNotifier {
  TranslatePacks._();
  static final instance = TranslatePacks._();

  TranslateEngine? _engine;
  Set<String>? _have;
  Future<void> _work = Future.value();
  bool _busy = false;

  /// Being downloaded or waiting for it, in order.
  final _wanted = <String>[];

  /// Languages that could not be downloaded the last time.
  final failed = <String>{};

  /// Another engine (in tests) has its own packs.
  void _follow() {
    if (identical(_engine, TranslateEngine.instance)) return;
    _engine = TranslateEngine.instance;
    _have = null;
    _wanted.clear();
    _busy = false;
    failed.clear();
  }

  /// Whether it is known what the phone has.
  bool get known {
    _follow();
    return _have != null;
  }

  /// The language being downloaded now.
  String? get loading {
    _follow();
    return _wanted.firstOrNull;
  }

  bool has(String lang) {
    _follow();
    return lang == 'en' || (_have?.contains(lang) ?? false);
  }

  List<String> missing(Iterable<String> langs) => [
    for (final l in langs)
      if (!has(l)) l,
  ];

  /// Looks at what is on the phone.
  Future<void> refresh() async {
    _follow();
    final engine = _engine!;
    if (!engine.available) return;
    try {
      final have = await engine.models();
      if (!identical(engine, _engine)) return;
      _have = have;
      notifyListeners();
    } catch (e) {
      debugPrint('translation packs unknown: $e');
    }
  }

  /// Downloads those of [langs] that are missing, one after another.
  Future<void> get(Iterable<String> langs) {
    for (final l in missing(langs)) {
      if (!_wanted.contains(l)) _wanted.add(l);
      failed.remove(l);
    }
    if (_wanted.isEmpty) return Future.value();
    notifyListeners();
    return _busy ? _work : _work = _download();
  }

  Future<void> _download() async {
    final engine = _engine!;
    _busy = true;
    while (_wanted.isNotEmpty) {
      final l = _wanted.first;
      try {
        await engine.download(l);
        (_have ??= {}).add(l);
      } catch (e) {
        debugPrint('translation pack $l not downloaded: $e');
        failed.add(l);
      }
      // Replaced meanwhile (in tests): this list is another engine's.
      if (!identical(engine, _engine)) return;
      _wanted.remove(l);
      if (_wanted.isEmpty) _busy = false;
      notifyListeners();
    }
  }
}
