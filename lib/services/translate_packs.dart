/// The language packs of live translation: which are on the phone, and
/// getting the missing ones when the user says so. A pack is 35 to 50 MB on
/// a phone and 1.3 GB on a PC (one for all languages), so none is downloaded
/// unasked.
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
    return _have != null || !_engine!.needsPacks;
  }

  /// The language being downloaded now.
  String? get loading {
    _follow();
    return _wanted.firstOrNull;
  }

  bool has(String lang) {
    _follow();
    return lang == 'en' ||
        !_engine!.needsPacks ||
        (_have?.contains(lang) ?? false);
  }

  List<String> missing(Iterable<String> langs) => [
    for (final l in langs)
      if (!has(l)) l,
  ];

  /// Looks at what is on the phone.
  Future<void> refresh() async {
    _follow();
    final engine = _engine!;
    if (!engine.available || !engine.needsPacks) return;
    try {
      final have = {...await engine.models()};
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

  bool _cancelled = false;

  /// 0 to 1 while a pack downloads, when the engine can tell.
  ValueListenable<double?>? get progress => TranslateEngine.instance.progress;

  /// Stops the download going on; the rest is not fetched either.
  void cancel() {
    _cancelled = true;
    TranslateEngine.instance.cancelDownload();
  }

  /// Removes the pack of an engine that has one for all languages.
  Future<void> removeAll() async {
    _follow();
    final engine = _engine!;
    if (!engine.onePack) return;
    await engine.delete('');
    await refresh();
  }

  Future<void> _download() async {
    final engine = _engine!;
    _busy = true;
    _cancelled = false;
    while (_wanted.isNotEmpty) {
      final l = _wanted.first;
      try {
        await engine.download(l);
        (_have ??= {}).add(l);
        if (engine.onePack) {
          _have = {...await engine.models()};
          _wanted.removeWhere((x) => x != l && has(x));
        }
      } catch (e) {
        debugPrint('translation pack $l not downloaded: $e');
        if (_cancelled) {
          _wanted.removeWhere((x) => x != l);
        } else {
          failed.add(l);
        }
      }
      // Replaced meanwhile (in tests): this list is another engine's.
      if (!identical(engine, _engine)) return;
      _wanted.remove(l);
      if (_wanted.isEmpty) _busy = false;
      notifyListeners();
    }
  }
}
