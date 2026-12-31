/// The language packs of live translation: which are on the phone, and
/// getting the missing ones when the user says so. A pack is 35 to 50 MB on
/// a phone and 1.3 GB on a PC (one for all languages), so none is downloaded
/// unasked.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../platform.dart';
import '../settings.dart';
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

  /// The phone did not say which packs it has.
  bool lookFailed = false;

  /// Longest wait for that answer.
  static const lookLimit = Duration(seconds: 20);

  /// Longest wait for one pack, so that a download that never ends does not
  /// keep the next one waiting.
  static const loadLimit = Duration(minutes: 10);

  /// No network at the moment. A download then does not fail: Android holds
  /// it until there is one again. Only watched once something was asked for.
  bool offline = false;
  StreamSubscription<List<ConnectivityResult>>? _net;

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
    lookFailed = false;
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
      final have = {...await engine.models().timeout(lookLimit)};
      if (!identical(engine, _engine)) return;
      _have = have;
      lookFailed = false;
      notifyListeners();
    } catch (e) {
      debugPrint('translation packs unknown: $e');
      if (!identical(engine, _engine)) return;
      lookFailed = _have == null;
      notifyListeners();
    }
  }

  Future<void> _watchNet() async {
    if (_net != null || !isAndroid) return;
    try {
      _net = Connectivity().onConnectivityChanged.listen(netChanged);
      netChanged(await Connectivity().checkConnectivity());
    } catch (e) {
      debugPrint('network unknown: $e');
    }
  }

  /// The network came, went or changed. Packs the user asked for that failed
  /// are fetched again on Wi-Fi, without another tap.
  @visibleForTesting
  void netChanged(List<ConnectivityResult> now) {
    final off = now.every((r) => r == ConnectivityResult.none);
    if (off != offline) {
      offline = off;
      notifyListeners();
    }
    if (now.contains(ConnectivityResult.wifi) &&
        failed.isNotEmpty &&
        Settings.instance.liveTranslate) {
      unawaited(get(List.of(failed)));
    }
  }

  /// Downloads those of [langs] that are missing, one after another.
  Future<void> get(Iterable<String> langs) {
    for (final l in missing(langs)) {
      if (!_wanted.contains(l)) _wanted.add(l);
      failed.remove(l);
    }
    if (_wanted.isEmpty) return Future.value();
    unawaited(_watchNet());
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
        // One that shows how far it is may take its time: 1.3 GB on a slow
        // line, and the user can stop it.
        await (engine.progress == null
            ? engine.download(l).timeout(loadLimit)
            : engine.download(l));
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
