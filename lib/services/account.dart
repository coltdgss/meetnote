/// The commercial edition's link to Meet Note's own server: an anonymous
/// key for this install, the plan and the AI minutes left, purchases to
/// verify, keys for online transcription, and the AI requests themselves. The server never gets audio,
/// and keeps no meeting text but what a user reports (see
/// server/README.md). The full edition never uses any of this.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_check.dart';
import 'http_util.dart';
import 'llm.dart' show assembleClaudeStream;
import 'usage.dart';

/// Where the server runs. Set when building; the default is the address
/// planned for release.
const accountServer = String.fromEnvironment(
  'MEETNOTE_API',
  defaultValue: 'https://meetnote.wtemple.app',
);

/// Provider id of the server's AI, next to 'claude', 'gemini'...
const managedProvider = 'meetnote';

/// [UsageLimitException] codes: no AI minutes left; no subscription; a part
/// only Premium includes; AI paused for all.
const planLimitCode = 'limit_plan';
const proNeededCode = 'limit_pro';
const premiumNeededCode = 'limit_premium';
const serviceLimitCode = 'limit_service';

/// The meeting's name towards the server: says nothing about it.
String meetingKey(String id) =>
    sha256.convert(utf8.encode('meetnote:$id')).toString().substring(0, 32);

/// The subscription as Google Play reports it.
class Subscription {
  const Subscription({
    required this.state,
    required this.expiresAt,
    required this.autoRenew,
    required this.trial,
    this.product = '',
  });

  /// The product in Play Console.
  final String product;

  /// active, in_grace_period, on_hold, paused, canceled, expired, pending.
  final String state;
  final DateTime expiresAt;
  final bool autoRenew;
  final bool trial;
}

/// A key for one connection to the speech service.
class ListenGrant {
  const ListenGrant({
    required this.id,
    required this.key,
    required this.host,
    required this.seconds,
    this.translate = false,
  });
  final String id;
  final String key;
  final String host;

  /// How long the connection may stay open.
  final int seconds;

  /// Whether it may translate too: only where the plan has that.
  final bool translate;

  static ListenGrant fromJson(Map<String, dynamic> j) {
    final host = '${j['host']}';
    // Sound only ever goes to the speech service.
    if (!RegExp(r'^stt-rt\.([a-z]{2}\.)?soniox\.com$').hasMatch(host)) {
      throw const FormatException('unknown speech service');
    }
    return ListenGrant(
      id: '${j['id']}',
      key: '${j['key']}',
      host: host,
      seconds: (j['max_seconds'] as num).toInt(),
      translate: j['translate'] == true,
    );
  }
}

/// The plan and what is left of it, as the server last said.
class PlanState {
  const PlanState({
    required this.plan,
    required this.limit,
    required this.used,
    required this.proMinutes,
    this.plusMinutes = 0,
    required this.trialMinutes,
    this.resetsAt,
    this.subscription,
    this.aiOn = true,
    this.liveNotes = false,
    this.reportMix = false,
    this.reportTranslate = false,
    this.sales = true,
    this.extra = 0,
    this.extraUntil,
    this.packSizes = const {},
    this.packDays = 0,
    this.packs = false,
    this.terms = const {},
    this.launchUntil,
    this.launchCustomers = 0,
    this.listenOffered = false,
    this.listenOn = false,
    this.listenLeft = 0,
    this.listenOver = 0,
    this.code = '',
    this.debt = 0,
    this.owed = 0,
  });

  /// 'free', 'plus' (the short report) or 'pro' (Premium, the whole one).
  final String plan;
  bool get subscribed => plan != 'free';
  bool get premium => plan == 'pro';

  /// AI minutes: this month, or in all during the free trial; none without
  /// a subscription. And used so far.
  final int limit;
  final int used;

  /// What Premium and Plus include a month, for the plans screen.
  final int proMinutes;
  final int plusMinutes;

  /// What the free trial includes in all.
  final int trialMinutes;
  final DateTime? resetsAt;
  final Subscription? subscription;
  final bool aiOn;
  final bool liveNotes;

  /// Two models share a report (see `mixedParts` in prompts.dart).
  final bool reportMix;

  /// The second language of a bilingual report is translated by the light
  /// model (see second_language.dart).
  final bool reportTranslate;
  final bool sales;

  /// Extra minutes bought on top, and when the first of them end. They are
  /// used after the month's own, and only with a paid plan.
  final int extra;
  final DateTime? extraUntil;

  /// What one pack adds, for how many days, and whether it is on sale to
  /// this customer.
  final Map<String, int> packSizes;
  final int packDays;
  final bool packs;

  /// Plans on sale that are paid once: years by product.
  final Map<String, int> terms;

  /// The launch price ends then, or with this many customers if that comes
  /// sooner. Null when there is none (any more): the server decides.
  final DateTime? launchUntil;
  final int launchCustomers;

  /// Stands on the plan page and in About (never in what is exported), so a
  /// published picture of them tells which install it came from.
  final String code;
  bool get launch => launchUntil?.isAfter(DateTime.now()) ?? false;

  /// The paid plans have online transcription now.
  final bool listenOffered;

  /// Online transcription is part of the plan and running, the minutes left
  /// for it, and how many a meeting may go past them.
  final bool listenOn;
  final int listenLeft;
  final int listenOver;

  /// Online minutes past the allowance: those of the period before, already
  /// taken off [limit], and those that the next period will be shorter by.
  final int debt;
  final int owed;

  /// How much of all the minutes that can be used now is used, 0 to 1.
  double get usedShare {
    final all = limit + (extraUsable ? extra : 0);
    return all <= 0 ? 1 : (1 - left / all).clamp(0.0, 1.0);
  }

  int get monthLeft => (limit - used).clamp(0, limit);
  bool get extraUsable => subscribed && subscription?.trial != true;

  /// All AI minutes that can be used now.
  int get left => monthLeft + (extraUsable ? extra : 0);

  /// Google Play could not take the payment: the plan works a few days more.
  bool get payGrace => subscribed && subscription?.state == 'in_grace_period';

  /// The payment kept failing: no plan until it is put right.
  bool get payHold => !subscribed && subscription?.state == 'on_hold';

  static PlanState fromJson(Map<String, dynamic> j) {
    DateTime? at(Object? v) =>
        v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    final sub = j['subscription'];
    final flags = j['flags'] as Map? ?? const {};
    return PlanState(
      plan: '${j['plan']}',
      limit: (j['minutes_limit'] as num).toInt(),
      used: (j['minutes_used'] as num).toInt(),
      proMinutes: (j['pro_minutes'] as num).toInt(),
      plusMinutes: (j['plus_minutes'] as num?)?.toInt() ?? 0,
      trialMinutes: (j['trial_minutes'] as num).toInt(),
      resetsAt: at(j['resets_at']),
      subscription: sub is Map
          ? Subscription(
              state: '${sub['state']}',
              expiresAt: at(sub['expires_at']) ?? DateTime(1970),
              autoRenew: sub['auto_renew'] == true,
              trial: sub['trial'] == true,
              product: '${sub['product'] ?? ''}',
            )
          : null,
      aiOn: flags['ai'] != false,
      liveNotes: flags['live_notes'] == true,
      reportMix: flags['report_mix'] == true,
      reportTranslate: flags['report_translate'] == true,
      sales: flags['sales'] != false,
      extra: (j['extra_minutes'] as num?)?.toInt() ?? 0,
      extraUntil: at(j['extra_expires_at']),
      packSizes: {
        for (final e in ((j['packs'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      },
      packDays: (j['pack_days'] as num?)?.toInt() ?? 0,
      packs: flags['packs'] == true,
      terms: {
        if (flags['terms'] == true)
          for (final e in ((j['terms'] as Map?) ?? const {}).entries)
            '${e.key}': (e.value as num).toInt(),
      },
      launchUntil: at((j['launch'] as Map?)?['until']),
      launchCustomers:
          ((j['launch'] as Map?)?['customers'] as num?)?.toInt() ?? 0,
      listenOffered: (j['listen'] as Map?)?['offered'] == true,
      listenOn: (j['listen'] as Map?)?['on'] == true,
      listenLeft: ((j['listen'] as Map?)?['left'] as num?)?.toInt() ?? 0,
      listenOver:
          ((j['listen'] as Map?)?['over_minutes'] as num?)?.toInt() ?? 0,
      code: '${j['code'] ?? ''}',
      debt: (j['debt_minutes'] as num?)?.toInt() ?? 0,
      owed: (j['owed_minutes'] as num?)?.toInt() ?? 0,
    );
  }
}

class Account extends ChangeNotifier {
  Account._();
  static final Account instance = Account._();

  static const _wait = Duration(seconds: 20);
  static const _tokenKey = 'account_token';
  static const _stateKey = 'account_state';

  final _secure = const FlutterSecureStorage();
  SharedPreferences? _prefs;
  String? _token;
  Future<String>? _registering;
  DateTime? _asked;

  /// The last known plan; null before the first contact with the server.
  PlanState? state;

  bool get isSubscribed => state?.subscribed ?? false;
  bool get isPremium => state?.premium ?? false;

  /// A plan that has been paid for, so not the free trial. The kept state of a
  /// device that stays offline ends a few days after the paid time.
  bool get paid {
    final s = state;
    if (s == null || !s.extraUsable) return false;
    final end = s.subscription?.expiresAt;
    return end == null ||
        DateTime.now().isBefore(end.add(const Duration(days: 3)));
  }

  /// Whether the plan includes online transcription, as last known.
  bool get hasOnline {
    final s = state;
    if (s == null || !s.listenOn) return false;
    final end = s.subscription?.expiresAt;
    return end == null ||
        DateTime.now().isBefore(end.add(const Duration(days: 3)));
  }

  /// Whether a meeting that starts now can be transcribed online.
  bool get canListen => hasOnline && state!.listenLeft > 0;

  bool get outOfMinutes {
    final s = state;
    return s != null && s.left <= 0;
  }

  /// Reads what was kept, then asks the server without holding up the app.
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final kept = _prefs!.getString(_stateKey);
    if (kept != null) {
      try {
        state = PlanState.fromJson(jsonDecode(kept) as Map<String, dynamic>);
      } catch (_) {
        // Written by another version: the server is asked anyway.
      }
    }
  }

  Uri _url(String path) => Uri.parse('$accountServer/v1/$path');

  Future<String> _key() async {
    if (_token != null) return _token!;
    try {
      _token = await _secure.read(key: _tokenKey);
    } catch (e) {
      debugPrint('account key unreadable: $e');
    }
    if (_token != null) return _token!;
    // Requests made at the same time share one registration.
    return _registering ??= _register().whenComplete(() => _registering = null);
  }

  Future<String> _register() async {
    final r = await httpClient
        .post(
          _url('register'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode(await appProof()),
        )
        .timeout(_wait);
    final token = decodeJson(_label, r)['token'] as String;
    await _secure.write(key: _tokenKey, value: token);
    return _token = token;
  }

  String get _label => providerLabel(managedProvider);

  /// Runs [call] with this install's key; a key the server no longer knows
  /// is replaced once.
  Future<T> _authed<T>(
    Future<T> Function(Map<String, String> auth) call,
  ) async {
    try {
      return await call({'authorization': 'Bearer ${await _key()}'});
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
      _token = null;
      await _secure.delete(key: _tokenKey);
      return call({'authorization': 'Bearer ${await _key()}'});
    }
  }

  DateTime? _proved;

  /// Shows the server again that this is the real app.
  Future<void> _prove() async {
    _proved = DateTime.now();
    await postJson('check', await appProof());
  }

  /// Runs [call]; when the server first wants to know whether this is the
  /// real app, tells it and tries once more.
  Future<T> _proven<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on ApiException catch (e) {
      if (e.status != 403 || !e.message.contains('check_app')) rethrow;
      await _prove();
      return call();
    }
  }

  Future<PlanState> _keep(http.Response r) async {
    final j = decodeJson(_label, r);
    final s = PlanState.fromJson(j);
    state = s;
    _asked = DateTime.now();
    await _prefs?.setString(_stateKey, jsonEncode(j));
    notifyListeners();
    // Ahead of time, so that no meeting waits for it; once a day at most.
    final at = _proved;
    if (j['app_check'] == true &&
        (at == null || DateTime.now().difference(at).inHours >= 24)) {
      unawaited(
        _prove().catchError((Object e) => debugPrint('app not checked: $e')),
      );
    }
    return s;
  }

  /// Asks the server for the plan. Throws when it cannot be reached.
  Future<PlanState> refresh() => _authed(
    (auth) async =>
        _keep(await httpClient.get(_url('me'), headers: auth).timeout(_wait)),
  );

  /// The same without failing, and only when the last answer is old.
  Future<void> refreshIfOld([Duration age = const Duration(minutes: 5)]) async {
    final at = _asked;
    if (at != null && DateTime.now().difference(at) < age) return;
    try {
      await refresh();
    } catch (e) {
      debugPrint('plan not refreshed: $e');
    }
  }

  /// Has the server check a Google Play purchase and link it to this
  /// install. Throws when Play does not confirm it.
  Future<PlanState> verifyPurchase(String token, String product) => _authed(
    (auth) async => _keep(
      await httpClient
          .post(
            _url('purchases/google'),
            headers: {...auth, 'content-type': 'application/json'},
            body: jsonEncode({'token': token, 'product': product}),
          )
          .timeout(_wait),
    ),
  );

  /// Deletes this install's key and counts on the server. The next use
  /// starts afresh; a subscription comes back with "Restore purchase".
  Future<void> deleteData() async {
    await _authed((auth) async {
      final r = await httpClient
          .delete(_url('me'), headers: auth)
          .timeout(_wait);
      decodeJson(_label, r);
    });
    _token = null;
    state = null;
    _asked = null;
    await _secure.delete(key: _tokenKey);
    await _prefs?.remove(_stateKey);
    notifyListeners();
  }

  /// One AI request; the finished message in Claude's format. [onStart] is
  /// called when the answer begins to arrive.
  Future<Map<String, dynamic>> ai(
    Map<String, dynamic> body, {
    void Function()? onStart,
  }) async {
    try {
      final r = await _proven(
        () => _authed(
          (auth) => postJsonStreamed(
            _label,
            _url('ai'),
            auth,
            body,
            assemble: assembleClaudeStream,
            onStart: onStart,
          ),
        ),
      );
      _asked = null; // Minutes were used: the next look asks again.
      return r;
    } on ApiException catch (e) {
      if (e.status == 402) {
        _asked = null;
        unawaited(refreshIfOld());
        throw UsageLimitException(
          e.message.contains('subscription_required')
              ? proNeededCode
              : e.message.contains('premium_required')
              ? premiumNeededCode
              : planLimitCode,
        );
      }
      if (e.message.contains('daily_cap') || e.message.contains('ai_paused')) {
        throw UsageLimitException(serviceLimitCode);
      }
      rethrow;
    }
  }

  /// Asks for a key to transcribe [meeting] online, [seconds] long so far;
  /// [part]: only that part of it, after the meeting.
  Future<ListenGrant> openListen({
    required String meeting,
    required double seconds,
    required bool translate,
    (double, double)? part,
  }) async {
    final ListenGrant g;
    try {
      g = ListenGrant.fromJson(
        await _proven(
          () => postJson('listen', {
            'meeting': meeting,
            'seconds': seconds,
            'translate': translate,
            if (part != null) 'again': {'from': part.$1, 'to': part.$2},
          }),
        ),
      );
    } on ApiException catch (e) {
      // What the app knows of the plan is out of date.
      if (e.status == 402) {
        _asked = null;
        unawaited(refreshIfOld());
      }
      rethrow;
    }
    _asked = null;
    return g;
  }

  /// Tells how long connection [id] has [heard], and how long the meeting is.
  /// Gives the minutes the plan has left and how many the meeting is past them.
  Future<({num left, num over})?> tickListen(
    String id, {
    required double heard,
    required double seconds,
    bool done = false,
    bool ok = false,
  }) async {
    final r = await postJson('listen/tick', {
      'id': id,
      'heard': heard,
      'seconds': seconds,
      'done': done,
      'ok': ok,
    });
    if (done) _asked = null; // Minutes were used.
    return switch ((r['left'], r['over'])) {
      (final num left, final num over) => (left: left, over: over),
      _ => null,
    };
  }

  /// Reports offensive or wrong AI content; the report's number. The server
  /// does not note which install sent it.
  Future<String> reportAi({
    required String reason,
    required String place,
    String note = '',
    String text = '',
  }) => _authed((auth) async {
    final r = await httpClient
        .post(
          _url('reports'),
          headers: {...auth, 'content-type': 'application/json'},
          body: jsonEncode({
            'reason': reason,
            'place': place,
            'note': note,
            'text': text,
          }),
        )
        .timeout(_wait);
    return decodeJson(_label, r)['id'] as String;
  });

  /// Suggests an improvement; the suggestion's number. Not linked to the
  /// install.
  Future<String> sendIdea({
    required String topic,
    required String text,
  }) async =>
      (await postJson('ideas', {'topic': topic, 'text': text}))['id'] as String;

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, Object?> body,
  ) => _authed((auth) async {
    final r = await httpClient
        .post(
          _url(path),
          headers: {...auth, 'content-type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(_wait);
    return decodeJson(_label, r);
  });

  Future<Map<String, dynamic>> getJson(String path) => _authed((auth) async {
    final r = await httpClient.get(_url(path), headers: auth).timeout(_wait);
    return decodeJson(_label, r);
  });

  /// Whether the user lets the app count which features are used. Off
  /// until they turn it on.
  bool get shareCounts => _prefs?.getBool('shareCounts') ?? false;
  Future<void> setShareCounts(bool v) async {
    await _prefs?.setBool('shareCounts', v);
    notifyListeners();
  }

  /// Adds one to a total on the server (see gss-core events.yaml): only the
  /// name goes, never what was in a meeting. Lost when offline.
  void count(String name, [String key = '']) {
    if (!shareCounts) return;
    unawaited(
      _authed((auth) async {
        await httpClient
            .post(
              _url('events'),
              headers: {...auth, 'content-type': 'application/json'},
              body: jsonEncode({
                'events': [
                  {'name': name, if (key.isNotEmpty) 'key': key},
                ],
              }),
            )
            .timeout(_wait);
      }).catchError((Object e) => debugPrint('count not sent: $e')),
    );
  }

  @visibleForTesting
  void reset([PlanState? s]) {
    _token = null;
    _asked = null;
    _proved = null;
    state = s;
    notifyListeners();
  }
}
