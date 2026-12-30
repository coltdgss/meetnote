/// Tips that say what is missing (language pack, space, network, AI key,
/// limits) and take the user straight to the fix, plus the guided pack
/// download that checks space and mobile data first.
library;

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../edition.dart';
import '../l10n.dart';
import '../main.dart' show messengerKey;
import '../services/account.dart';
import '../services/fetch_file.dart' show downloadInterrupted;
import '../services/llm.dart';
import '../services/local_speech.dart';
import '../services/mic_watch.dart';
import '../services/readiness.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'language_packs_screen.dart';
import 'plans_screen.dart';
import 'settings_screen.dart';
import 'spotlight.dart';

/// Where the app can tell whether the phone is online (and tests are not).
bool get _netKnown => Platform.isAndroid || Platform.isWindows;

/// Packs bigger than this ask before using mobile data.
const _askOnDataBytes = 30 * 1000 * 1000;

/// About one meeting: the time to think of extra AI minutes.
const _fewMinutes = 60;

/// What the app knows now, for [readyTips]. [langs] defaults to the
/// languages the user usually records in.
Future<ReadyState> gatherReadyState({List<String>? langs}) async {
  final s = Settings.instance;
  final u = Usage.instance;
  final packs = LocalPacks.instance;
  var online = true;
  if (_netKnown) {
    try {
      final c = await Connectivity().checkConnectivity();
      online = !c.every((x) => x == ConnectivityResult.none);
    } catch (_) {}
  }
  final chosen = s.isFree ? 'gemini' : s.llmProvider;
  final now = DateTime.now();
  final plan = isPlayEdition ? Account.instance.state : null;
  return ReadyState(
    liveStt: s.liveStt,
    isFree: s.isFree,
    langs: langs ?? usualMeetingLangs(s),
    installed: packs.installed,
    downloading: Map.of(packs.downloading),
    packErrors: Map.of(packs.errors),
    freeBytes: await MicPlatform.freeBytes(),
    online: online,
    llmChain: s.llmChain,
    sttKey: s.hasKey(Settings.keyFor(s.effectiveStt)),
    cloudLive: s.cloudLive,
    freeLeft: u.freeRequestsLeft,
    budget: u.monthlyBudget,
    spent: u.spentThisMonth,
    creditOut: [
      for (final p in {...s.llmChain, s.effectiveStt})
        if ((u.creditLeft(p) ?? 1) <= 0) p,
    ],
    chosenLlm: chosen,
    planOut: isPlayEdition && Account.instance.outOfMinutes,
    planFree: isPlayEdition && !Account.instance.isSubscribed,
    planReset: plan?.resetsAt == null ? null : planDate(plan!.resetsAt!),
    planLeft: plan != null && plan.left <= _fewMinutes ? plan.left : null,
    packsOn: plan != null && plan.packs,
    payUntil: plan != null && plan.payGrace
        ? planDate(plan.subscription!.expiresAt)
        : null,
    payHold: plan?.payHold ?? false,
    payPlan: plan == null ? '' : planName(plan),
    failing: {
      for (final e in FallbackAnalyzer.failedAt.entries)
        if (now.difference(e.value) < FallbackAnalyzer.penalty) e.key,
    },
  );
}

/// Does what a tip's button says.
Future<void> runTipAction(
  BuildContext context,
  TipAction action, {
  LocalPack? pack,
}) async {
  switch (action) {
    case TipAction.downloadPack:
      if (pack != null) await guidedPackDownload(context, pack);
    case TipAction.openPacks:
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const LanguagePacksScreen()));
    case TipAction.openStorage:
      await MicPlatform.openStorage();
    case TipAction.openAi:
      openSettingsPage(context, 'ai');
    case TipAction.openPlans:
      await openPlans(context, 'ready');
    case TipAction.fixPayment:
      await openSubscriptions();
    case TipAction.useOffline:
      await Settings.instance.set('liveStt', 'local');
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(t('tip_offline_on'))),
      );
  }
}

/// Downloads [p] after checking there is room and, on mobile data, asking
/// whether to use it now or wait for Wi-Fi. Says when it is ready.
Future<void> guidedPackDownload(BuildContext context, LocalPack p) async {
  await RemovedPacks.set(p.id, removed: false);
  final need = packNeedsBytes(p);
  final free = await MicPlatform.freeBytes();
  if (free != null && free < need) {
    if (!context.mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('tip_pack_space').replaceAll('{x}', p.name)),
        content: Text(
          t('tip_pack_space_desc')
              .replaceAll('{need}', '${(need / 1e6).round()}')
              .replaceAll('{free}', '${(free / 1e6).round()}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('tip_open_storage')),
          ),
        ],
      ),
    );
    if (open == true) await MicPlatform.openStorage();
    return;
  }
  var net = <ConnectivityResult>[];
  if (_netKnown) {
    try {
      net = await Connectivity().checkConnectivity();
    } catch (_) {}
  }
  if (net.isNotEmpty && net.every((x) => x == ConnectivityResult.none)) {
    messengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(t('tip_pack_no_net'))),
    );
    return;
  }
  final wifi =
      net.contains(ConnectivityResult.wifi) ||
      net.contains(ConnectivityResult.ethernet);
  if (net.isNotEmpty && !wifi && p.downloadBytes > _askOnDataBytes) {
    if (!context.mounted) return;
    final mb = '${(p.downloadBytes / 1e6).round()}';
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('tip_data_title')),
        content: Text(
          t('tip_data_desc').replaceAll('{x}', p.name).replaceAll('{mb}', mb),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'wifi'),
            child: Text(t('tip_wait_wifi')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'now'),
            child: Text(t('tip_download_now')),
          ),
        ],
      ),
    );
    if (choice == 'wifi') {
      await WifiPackQueue.add(p.id);
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(t('tip_wifi_queued').replaceAll('{x}', p.name))),
      );
      return;
    }
    if (choice != 'now') return;
  }
  await _downloadAndSay(p);
}

/// How often each pack was continued by itself since the app started.
final Map<String, int> _resumes = {};

Future<void> _downloadAndSay(LocalPack p) async {
  final packs = LocalPacks.instance;
  await packs.download(p);
  if (packs.installed.contains(p.id)) {
    _resumes.remove(p.id);
  } else if ((packs.errors[p.id] ?? '').contains(downloadInterrupted) &&
      (_resumes[p.id] ?? 0) < 3) {
    // Goes on by itself the next time the device joins Wi-Fi.
    _resumes[p.id] = (_resumes[p.id] ?? 0) + 1;
    await WifiPackQueue.add(p.id, checkNow: false);
  }
  final text = packs.installed.contains(p.id)
      ? t('pack_downloaded').replaceAll('{x}', p.name)
      : packs.errors.containsKey(p.id)
      ? t('tip_pack_err').replaceAll('{x}', p.name)
      : null;
  if (text != null) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(text)));
  }
}

/// The pack meeting language [lang] needs when on-device transcription
/// is on, or no online speech service has a key (the transcript is then
/// always made on the device), and no installed pack serves it yet (for a
/// mix such as Việt + English, or auto-detect, that is Whisper); null when
/// nothing is missing.
LocalPack? missingPackFor(String lang) {
  final s = Settings.instance;
  if (s.liveStt != 'local' && s.hasKey(s.sttKey)) return null;
  final packs = LocalPacks.instance;
  final p = localPackFor(lang, packs.installed);
  if (p == null || packs.installed.contains(p.id)) return null;
  return p;
}

/// Gets the pack meeting language [lang] needs, without a question when
/// possible: at once on Wi-Fi (or a cable) when there is room, otherwise
/// as soon as the device is on Wi-Fi. Returns the pack it is getting, or
/// null when nothing was missing or there is no room.
Future<LocalPack?> prefetchPackFor(String lang) async {
  final packs = LocalPacks.instance;
  try {
    await packs.refresh();
  } catch (_) {}
  final p = missingPackFor(lang);
  if (p == null) {
    unawaited(_fetchBetter(lang));
    return null;
  }
  if (packs.downloading.containsKey(p.id)) return p;
  if (!await _fetchQuietly(p)) return null;
  // Waiting for Wi-Fi, this ends at once: the rest comes another time.
  unawaited(packs.downloaded(p.id).then((_) => _fetchBetter(lang)));
  return p;
}

/// Downloads [p] now on Wi-Fi (or when small), otherwise once on Wi-Fi.
/// False when there is no room for it.
Future<bool> _fetchQuietly(LocalPack p) async {
  final free = await MicPlatform.freeBytes();
  if (free != null && free < packNeedsBytes(p)) return false;
  var net = <ConnectivityResult>[];
  if (_netKnown) {
    try {
      net = await Connectivity().checkConnectivity();
    } catch (_) {}
  }
  final wifi =
      net.contains(ConnectivityResult.wifi) ||
      net.contains(ConnectivityResult.ethernet);
  if (net.isEmpty || wifi || p.downloadBytes <= _askOnDataBytes) {
    if (net.isNotEmpty && net.every((x) => x == ConnectivityResult.none)) {
      await WifiPackQueue.add(p.id);
    } else {
      unawaited(_downloadAndSay(p));
    }
  } else {
    await WifiPackQueue.add(p.id);
  }
  return true;
}

/// [lang] can be transcribed on the device already: gets the packs that
/// make it more accurate, one after the other so room is checked for each.
/// A pack the user removed is not fetched again.
Future<void> _fetchBetter(String lang) async {
  final s = Settings.instance;
  if (s.liveStt != 'local' && s.hasKey(s.sttKey)) return;
  final packs = LocalPacks.instance;
  final removed = await RemovedPacks.ids();
  for (final p in betterPacksFor(lang, packs.installed)) {
    if (removed.contains(p.id) || packs.downloading.containsKey(p.id)) continue;
    await _fetchQuietly(p);
    await packs.downloaded(p.id);
  }
}

/// Packs the user deleted: not fetched again as an improvement, only when
/// the user downloads them or nothing else can transcribe the language.
class RemovedPacks {
  static const _key = 'packsRemoved';

  static Future<Set<String>> ids() async => {
    ...?(await SharedPreferences.getInstance()).getStringList(_key),
  };

  static Future<void> set(String id, {required bool removed}) async {
    final now = await ids();
    if (removed ? now.add(id) : now.remove(id)) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, now.toList());
    }
  }
}

/// Packs the user chose to download once on Wi-Fi. Kept across restarts;
/// [start] downloads them when the phone joins Wi-Fi.
class WifiPackQueue {
  static const _key = 'packsWaitWifi';
  static StreamSubscription<List<ConnectivityResult>>? _sub;

  static Future<List<String>> ids() async =>
      (await SharedPreferences.getInstance()).getStringList(_key) ?? [];

  /// [checkNow] false waits for the next change of network, so a download
  /// that just failed on this Wi-Fi does not start again at once.
  static Future<void> add(String id, {bool checkNow = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _key,
      {...?prefs.getStringList(_key), id}.toList(),
    );
    await start(checkNow: checkNow);
  }

  /// Listens for Wi-Fi while packs wait; called at app start too.
  static Future<void> start({bool checkNow = true}) async {
    if (!_netKnown || _sub != null || (await ids()).isEmpty) return;
    try {
      final changes = Connectivity().onConnectivityChanged;
      if (checkNow) {
        _sub = changes.listen(_check);
        _check(await Connectivity().checkConnectivity());
      } else {
        // Android tells the current network first: wait until it is lost.
        final now = await Connectivity().checkConnectivity();
        var same = true;
        _sub = changes.listen((r) {
          if (same && setEquals(r.toSet(), now.toSet())) return;
          same = false;
          _check(r);
        });
      }
    } catch (_) {}
  }

  static Future<void> _check(List<ConnectivityResult> r) async {
    if (!r.contains(ConnectivityResult.wifi) &&
        !r.contains(ConnectivityResult.ethernet)) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final waiting = prefs.getStringList(_key) ?? [];
    if (waiting.isEmpty) return;
    await prefs.remove(_key);
    await _sub?.cancel();
    _sub = null;
    for (final id in waiting) {
      final p = localPacks.where((p) => p.id == id).firstOrNull;
      // Finished by hand meanwhile: not fetched twice.
      if (p == null || LocalPacks.instance.installed.contains(id)) continue;
      unawaited(_downloadAndSay(p));
    }
  }
}

/// The tips for now, each with its fix button and "Later" (hidden for a
/// day). [langs] narrows pack tips to these meeting languages; [skipPacks]
/// leaves pack tips to a screen that has its own.
class ReadyTipsCard extends StatefulWidget {
  const ReadyTipsCard({
    super.key,
    this.langs,
    this.skipPacks = false,
    this.max = 2,
  });
  final List<String>? langs;
  final bool skipPacks;

  /// Shown at once; the rest behind "N more".
  final int max;

  @override
  State<ReadyTipsCard> createState() => _ReadyTipsCardState();
}

class _ReadyTipsCardState extends State<ReadyTipsCard>
    with WidgetsBindingObserver {
  List<ReadyTip> _tips = [];
  Map<String, int> _hidden = {};
  bool _all = false;
  StreamSubscription<List<ConnectivityResult>>? _net;
  late final Listenable _watch = Listenable.merge([
    Settings.instance,
    LocalPacks.instance,
    Usage.instance,
    Account.instance,
  ]);

  static const _hideFor = Duration(days: 1);

  @override
  void initState() {
    super.initState();
    _watch.addListener(_update);
    WidgetsBinding.instance.addObserver(this);
    if (_netKnown) {
      _net = Connectivity().onConnectivityChanged.listen((_) => _update());
    }
    unawaited(_start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_askPlan());
  }

  /// A failed payment is known to the server only. Asks when the app opens
  /// or comes back, and at once while there is trouble, so that the tip goes
  /// away after the payment was put right. An install that never used the
  /// server is not registered by this.
  Future<void> _askPlan() async {
    final s = Account.instance.state;
    if (!isPlayEdition || s == null) return;
    await Account.instance.refreshIfOld(
      s.payGrace || s.payHold ? Duration.zero : const Duration(hours: 1),
    );
  }

  Future<void> _start() async {
    unawaited(_askPlan());
    if (Settings.instance.liveStt == 'local') {
      try {
        await LocalPacks.instance.refresh();
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    _hidden = {
      for (final k in prefs.getKeys())
        if (k.startsWith('tipHide_')) k.substring(8): prefs.getInt(k) ?? 0,
    };
    await _update();
  }

  @override
  void didUpdateWidget(ReadyTipsCard old) {
    super.didUpdateWidget(old);
    if (old.langs?.join() != widget.langs?.join()) unawaited(_update());
  }

  Future<void> _update() async {
    final state = await gatherReadyState(langs: widget.langs);
    var tips = readyTips(state);
    // Without tips, only what would cost the customer their plan is said.
    if (!Settings.instance.readyTips) {
      tips = [
        for (final tip in tips)
          if (tip.action == TipAction.fixPayment) tip,
      ];
    }
    if (widget.skipPacks) tips = tips.where((e) => e.pack == null).toList();
    if (mounted) setState(() => _tips = tips);
  }

  Future<void> _later(ReadyTip tip) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() => _hidden[tip.id] = now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('tipHide_${tip.id}', now);
  }

  @override
  void dispose() {
    _watch.removeListener(_update);
    WidgetsBinding.instance.removeObserver(this);
    _net?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final shown = [
      for (final tip in _tips)
        if (tip.once
            ? !_hidden.containsKey(tip.id)
            : now - (_hidden[tip.id] ?? 0) > _hideFor.inMilliseconds)
          tip,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final first = _all ? shown : shown.take(widget.max).toList();
    final more = shown.length - first.length;
    return Column(
      key: const ValueKey('ready_tips'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final tip in first) ReadyTipTile(tip, onLater: () => _later(tip)),
        if (more > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => _all = true),
              child: Text(t('tip_more').replaceAll('{n}', '$more')),
            ),
          ),
      ],
    );
  }
}

/// One tip: what is missing, why, and the buttons to fix it or put it off.
class ReadyTipTile extends StatelessWidget {
  const ReadyTipTile(this.tip, {super.key, required this.onLater});
  final ReadyTip tip;
  final VoidCallback onLater;

  void _run(BuildContext context) {
    if (tip.once) onLater();
    runTipAction(context, tip.action!, pack: tip.pack);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = tip.warn
        ? scheme.tertiaryContainer
        : scheme.surfaceContainerHigh;
    final fg = tip.warn ? scheme.onTertiaryContainer : scheme.onSurface;
    return Card(
      key: ValueKey('tip_${tip.id}'),
      color: bg,
      margin: const EdgeInsets.fromLTRB(0, 4, 0, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _icon(tip),
                  size: 22,
                  color: tip.warn ? scheme.tertiary : scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tip.title,
                        style: theme.textTheme.titleSmall?.copyWith(color: fg),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tip.body,
                        style: theme.textTheme.bodySmall?.copyWith(color: fg),
                      ),
                      if (tip.progress != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8, right: 8),
                          child: LinearProgressIndicator(value: tip.progress),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                TextButton(onPressed: onLater, child: Text(t('tip_later'))),
                if (tip.second != null)
                  TextButton(
                    onPressed: () =>
                        runTipAction(context, tip.second!, pack: tip.pack),
                    child: Text(tip.secondLabel!),
                  ),
                if (tip.action != null)
                  Spotlight(
                    id: 'pack',
                    text: t('spot_pack'),
                    when: tip.action == TipAction.downloadPack,
                    onTap: () => _run(context),
                    child: FilledButton.tonal(
                      onPressed: () => _run(context),
                      child: Text(tip.actionLabel!),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static IconData _icon(ReadyTip tip) {
    if (tip.pack != null) {
      return tip.progress != null
          ? Icons.downloading
          : Icons.download_for_offline_outlined;
    }
    if (tip.id.startsWith('net')) return Icons.wifi_off;
    if (tip.id.startsWith('pay')) return Icons.credit_card_off_outlined;
    if (tip.id.endsWith('key')) return Icons.key_off_outlined;
    return Icons.error_outline;
  }
}
