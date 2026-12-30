/// The language packs of live translation: which are on the phone, and
/// getting the missing ones when the user says so. A pack is 35 to 50 MB, so
/// none is downloaded unasked.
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
      final have = await engine.models().timeout(lookLimit);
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

  Future<void> _download() async {
    final engine = _engine!;
    _busy = true;
    while (_wanted.isNotEmpty) {
      final l = _wanted.first;
      try {
        await engine.download(l).timeout(loadLimit);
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
