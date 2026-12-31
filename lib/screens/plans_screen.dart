/// The plan, the AI minutes left and the subscription (commercial
/// edition). Patterns from the UI-UX catalogue v7.35:
/// ho-hop-ghi-am-ai/goi-tra-phi-minh-bach (year or month, a clear price,
/// the date of the first charge, restore), kiem-tien/tuong-phi-sau-khi-
/// thay-ket-qua (the offer comes after the customer's own result, with a
/// free way on), kiem-tien/huy-goi-ba-buoc-khong-giau-nut (cancelling is
/// never hidden) and kiem-tien/the-hong-goi-van-con-sau-ngay (a failed
/// payment says how long the plan still works).
library;

import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../languages.dart';
import '../legal.dart';
import '../platform.dart';
import '../services/account.dart';
import '../services/ai_translator.dart' show applyTranslateEngine;
import '../services/billing.dart';
import '../services/improve.dart';
import '../services/reminders.dart';
import '../settings.dart';
import 'improve_screen.dart';
import 'legal_screen.dart';
import 'widgets.dart';

/// Opens the plans; [from] says where the customer was (quota, settings,
/// report, ready or speakers), for the anonymous counts.
Future<void> openPlans(BuildContext context, String from) {
  Account.instance.count('gss_paywall_view', from);
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const PlansScreen()));
}

String planDate(DateTime d) => DateFormat.yMMMd(
  localeOf(Settings.instance.effectiveUiLang).toLanguageTag(),
).format(d);

String tierName(PlanTier tier) =>
    t(tier == PlanTier.plus ? 'plan_name_plus' : 'plan_name_pro');

/// The plan the customer has, or had while its payment is put right.
String planName(PlanState s) {
  final tier = s.subscribed
      ? (s.premium ? PlanTier.premium : PlanTier.plus)
      : PlanTier.of(s.subscription?.product ?? '') ?? PlanTier.premium;
  return tierName(tier);
}

/// "Premium · 540 of 600 AI minutes left" or "Free", for the settings menu.
String planSummary() {
  final s = Account.instance.state;
  if (s == null || !s.subscribed) return t('plan_name_free');
  final extra = s.extraUsable && s.extra > 0
      ? ' ${t('plan_extra_short').replaceAll('{n}', '${s.extra}')}'
      : '';
  return '${planName(s)} · ${planLeft(s)}$extra';
}

/// Minutes of a meeting that went past the allowance: taken off this period,
/// and to be taken off the next one.
List<String> debtLines(PlanState s) => [
  if (s.debt > 0) t('usage_debt').replaceAll('{n}', '${s.debt}'),
  if (s.owed > 0) t('usage_owed').replaceAll('{n}', '${s.owed}'),
];

/// What happens when the minutes end during a meeting, said before buying.
String? overHelp(PlanState? s) =>
    s == null || !s.listenOffered || s.listenOver <= 0
    ? null
    : t('plan_over_help').replaceAll('{n}', '${s.listenOver}');

/// The month's minutes; the extra ones are told apart, as they end on
/// another day.
String planLeft(PlanState s) =>
    t('plan_left')
        .replaceAll('{n}', '${s.monthLeft}')
        .replaceAll('{m}', '${s.limit}');

/// Where Google Play lets the customer cancel or fix the payment.
Uri _playSubscriptions() {
  final had = Account.instance.state?.subscription?.product ?? '';
  final sku = PlanTier.of(had)?.product ?? proProductId;
  return Uri.parse(
    'https://play.google.com/store/account/subscriptions'
    '?sku=$sku&package=com.gsslabs.meetnote',
  );
}

/// Until when the launch price is offered, or null when there is none.
String? launchLine() {
  final s = Account.instance.state;
  if (s == null || !s.launch || !s.sales) return null;
  return t('plan_launch')
      .replaceAll('{d}', planDate(s.launchUntil!))
      .replaceAll('{n}', '${s.launchCustomers}');
}

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  List<PlanOffer>? _offers;
  List<PackOffer> _packs = const [];
  bool _loading = true;
  bool _busy = false;
  bool _offline = false;
  PlanPeriod _period = PlanPeriod.yearly;
  PlanTier _tier = PlanTier.premium;
  String? _note;
  late final StreamSubscription<BuyResult> _results;

  @override
  void initState() {
    super.initState();
    _results = Billing.instance.results.listen(_onResult);
    _load();
  }

  @override
  void dispose() {
    _results.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    var offline = false;
    try {
      await Account.instance.refresh();
    } catch (e) {
      debugPrint('plan: $e');
      offline = true;
    }
    List<PlanOffer>? offers;
    try {
      final s = Account.instance.state;
      offers = await Billing.instance.offers(
        launch: s?.launch ?? false,
        trial: s?.subscribed != true,
        terms: s?.terms ?? const {},
      );
    } catch (e) {
      debugPrint('prices: $e');
    }
    var packs = const <PackOffer>[];
    if (Account.instance.state case final s? when s.packs) {
      try {
        packs = await Billing.instance.packs(s.packSizes);
      } catch (e) {
        debugPrint('extra minutes: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _offline = offline;
      _offers = offers;
      _packs = packs;
      _loading = false;
      if (offers != null &&
          offers.isNotEmpty &&
          !offers.any((o) => o.period == _period)) {
        _period = offers.first.period;
      }
    });
  }

  void _onResult(BuyResult r) {
    if (!mounted) return;
    final now = Account.instance.state;
    setState(() {
      _busy = false;
      _note = switch (r) {
        BuyResult.done => t(
          'plan_ok',
        ).replaceAll('{plan}', now == null ? tierName(_tier) : planName(now)),
        BuyResult.pending => t(
          'plan_pending',
        ).replaceAll('{plan}', tierName(_tier)),
        BuyResult.packDone => t(
          'more_ok',
        ).replaceAll('{n}', '${Billing.instance.packAdded}'),
        BuyResult.packPending => t('more_pending'),
        BuyResult.cancelled => null,
        BuyResult.nothing => t('plan_nothing'),
        BuyResult.unchecked => t('plan_unchecked'),
        BuyResult.devices => t('plan_devices'),
        BuyResult.failed => t('plan_failed'),
      };
    });
  }

  Future<void> _buy(PlanOffer o, {required bool upgrade}) {
    _tier = o.tier; // For the note that follows.
    return _pay(() => Billing.instance.buy(o, upgrade: upgrade));
  }

  Future<void> _pay(Future<void> Function() open) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await open();
    } catch (e) {
      debugPrint('buy: $e');
      _onResult(BuyResult.failed);
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    await Billing.instance.restore();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('plan_page'))),
    body: SafeArea(
      top: false,
      child: Readable(
        maxWidth: 640,
        child: ListenableBuilder(
          listenable: Account.instance,
          builder: (context, _) {
            final s = Account.instance.state;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_note != null) _NoteCard(_note!),
                _NowCard(state: s, offline: _offline, loading: _loading),
                const SizedBox(height: 16),
                if (s == null || !s.subscribed)
                  ..._choose(context, s)
                else if (_canUpgrade(s))
                  ..._choose(context, s, upgrade: true),
                if (s != null && s.packs && _packs.isNotEmpty)
                  _PackCard(
                    days: s.packDays,
                    offers: _packs,
                    onBuy: _busy
                        ? null
                        : (p) => _pay(() => Billing.instance.buyPack(p)),
                  ),
                const SizedBox(height: 8),
                ..._links(context, s),
                const InstallCode(),
              ],
            );
          },
        ),
      ),
    ),
  );

  /// From Plus to Premium: only with a plan that is paid for and runs, and
  /// where Play sells Premium.
  bool _canUpgrade(PlanState s) =>
      !s.premium &&
      s.sales &&
      s.subscription?.trial != true &&
      s.subscription?.state == 'active' &&
      // Bought once for years: Play cannot turn it into a subscription.
      s.subscription?.product != plusTermProductId &&
      (_offers ?? const []).any((o) => o.tier == PlanTier.premium);

  /// The paid plans under each other (Free stands above, as the plan now), by the month or by the year; under them
  /// what is charged and when, then the button and the free way on.
  List<Widget> _choose(
    BuildContext context,
    PlanState? s, {
    bool upgrade = false,
  }) {
    final theme = Theme.of(context);
    final all = [
      for (final o in _offers ?? const <PlanOffer>[])
        if (!upgrade || o.tier == PlanTier.premium) o,
    ];
    final periods = {for (final o in all) o.period};
    const names = {
      PlanPeriod.monthly: 'plan_monthly',
      PlanPeriod.yearly: 'plan_yearly',
      PlanPeriod.threeYears: 'plan_3y',
    };
    final offers = [
      for (final o in all)
        if (o.period == _period) o,
    ];
    final picked =
        offers.where((o) => o.tier == _tier).firstOrNull ?? offers.firstOrNull;
    final launch = offers.any((o) => o.launch) ? launchLine() : null;
    final hasPlus = all.any((o) => o.tier == PlanTier.plus);
    return [
      if (s != null && !s.sales)
        Text(t('plan_sales_off'))
      else if (_loading && _offers == null)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          ),
        )
      else if (picked == null)
        Row(
          children: [
            Expanded(child: Text(t('plan_no_prices'))),
            TextButton(onPressed: _load, child: Text(t('retry'))),
          ],
        )
      else ...[
        if (periods.length > 1) ...[
          SegmentedButton<PlanPeriod>(
            key: const ValueKey('plan_period'),
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
            segments: [
              for (final p in PlanPeriod.values)
                if (periods.contains(p) || p != PlanPeriod.threeYears)
                  ButtonSegment(
                    value: p,
                    label: Text(t(names[p]!), textAlign: TextAlign.center),
                  ),
            ],
            selected: {_period},
            onSelectionChanged: (v) => setState(() => _period = v.first),
          ),
          const SizedBox(height: 12),
        ],
        if (launch != null) _LaunchNote(launch),
        for (final o in offers)
          _TierCard(
            offer: o,
            state: s,
            hasPlus: hasPlus || upgrade,
            saving: _saving(o, all),
            selected: o == picked,
            onTap: offers.length < 2
                ? null
                : () => setState(() => _tier = o.tier),
          ),
        const SizedBox(height: 8),
        Text(_terms(picked), key: const ValueKey('plan_terms')),
        if (upgrade) ...[
          const SizedBox(height: 4),
          Text(t('plan_upgrade_note')),
        ],
        if (picked.trialDays > 0 && s != null) ...[
          const SizedBox(height: 4),
          Text(
            t('plan_trial_min').replaceAll('{n}', '${s.trialMinutes}'),
            key: const ValueKey('plan_trial_min'),
          ),
        ],
        if (overHelp(s) case final help? when !upgrade) ...[
          const SizedBox(height: 4),
          Text(help, key: const ValueKey('plan_over_help')),
        ],
        const SizedBox(height: 4),
        Text(
          t(picked.once ? 'plan_once_note' : 'plan_renew_note')
              .replaceAll('{plan}', tierName(picked.tier)),
          key: const ValueKey('plan_renew_note'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: ValueKey(upgrade ? 'plan_upgrade' : 'plan_buy'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _busy ? null : () => _buy(picked, upgrade: upgrade),
          child: Text(
            upgrade
                ? t('plan_upgrade').replaceAll('{plan}', tierName(picked.tier))
                : picked.trialDays > 0
                ? t('plan_start_trial').replaceAll('{n}', '${picked.trialDays}')
                : t(picked.once ? 'plan_buy_once' : 'plan_subscribe'),
            textAlign: TextAlign.center,
          ),
        ),
      ],
      const SizedBox(height: 4),
      if (!upgrade)
        TextButton(
          key: const ValueKey('plan_stay'),
          style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(t('plan_stay_free')),
        )
      else
        const SizedBox(height: 12),
    ];
  }

  /// What is charged and when, before the button.
  String _terms(PlanOffer o) {
    if (o.once) {
      final now = DateTime.now();
      return t('plan_pay_3y')
          .replaceAll('{p}', o.price)
          .replaceAll(
            '{d}',
            planDate(DateTime(now.year + 3, now.month, now.day)),
          );
    }
    final per = o.period == PlanPeriod.yearly ? 'year' : 'month';
    final first = DateTime.now().add(Duration(days: o.trialDays));
    return t(
          'plan_${o.launch ? 'launch_' : ''}'
          '${o.trialDays > 0 ? 'trial' : 'pay'}_$per',
        )
        .replaceAll('{n}', '${o.trialDays}')
        .replaceAll('{m}', '${o.introCount}')
        .replaceAll('{p}', o.price)
        .replaceAll('{q}', o.laterPrice ?? o.price)
        .replaceAll('{d}', planDate(first));
  }

  /// How much less a month costs than with the same plan by the month, in
  /// percent. Only prices of the same kind are compared.
  static int _saving(PlanOffer o, List<PlanOffer> all) {
    final m = all
        .where((e) => e.period == PlanPeriod.monthly && e.tier == o.tier)
        .firstOrNull;
    if (o.period == PlanPeriod.monthly ||
        m == null ||
        m.micros <= 0 ||
        m.launch != o.launch ||
        m.currency != o.currency) {
      return 0;
    }
    return ((1 - o.perMonth / m.perMonth) * 100).floor();
  }

  List<Widget> _links(BuildContext context, PlanState? s) {
    Widget row(String key, IconData icon, String label, VoidCallback? onTap) =>
        ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
          onTap: onTap,
        );
    return [
      const Divider(),
      if (s?.subscription != null &&
          s!.subscription!.product != plusTermProductId)
        row(
          'plan_manage',
          Icons.open_in_new,
          t('plan_manage'),
          openSubscriptions,
        ),
      if (s == null || !s.subscribed)
        row(
          'plan_restore',
          Icons.restore,
          t('plan_restore'),
          _busy ? null : _restore,
        ),
      row(
        'plan_terms_link',
        Icons.description_outlined,
        t('legal_terms'),
        () => openLegalDoc(context, LegalDoc.terms),
      ),
      row(
        'plan_privacy_link',
        Icons.privacy_tip_outlined,
        t('legal_privacy'),
        () => openLegalDoc(context, LegalDoc.privacy),
      ),
    ];
  }
}

Future<void> openSubscriptions() =>
    launchUrl(_playSubscriptions(), mode: LaunchMode.externalApplication);

class _NoteCard extends StatelessWidget {
  const _NoteCard(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Card(
      key: const ValueKey('plan_note'),
      margin: const EdgeInsets.only(bottom: 12),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(padding: const EdgeInsets.all(16), child: Text(text)),
    ),
  );
}

/// The plan now: minutes left, when they come back, and what happens to
/// the subscription next.
class _NowCard extends StatelessWidget {
  const _NowCard({
    required this.state,
    required this.offline,
    required this.loading,
  });
  final PlanState? state;
  final bool offline;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = state;
    final sub = s?.subscription;
    final trouble =
        sub != null && const {'in_grace_period', 'on_hold'}.contains(sub.state);
    final line = sub == null ? null : _subLine(s!, sub);
    return Card(
      key: const ValueKey('plan_now'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s?.subscribed == true ? planName(s!) : t('plan_name_free'),
              style: theme.textTheme.titleLarge,
            ),
            if (s?.subscribed != true) ...[
              const SizedBox(height: 8),
              Text(t('plan_free_now')),
              _feature(context, t('plan_f_send')),
            ] else if (s != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: s.limit == 0 ? 0 : s.monthLeft / s.limit,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 8),
              Text(planLeft(s), style: theme.textTheme.titleMedium),
              if (s.resetsAt case final d?)
                Text(t('plan_resets').replaceAll('{d}', planDate(d))),
              for (final line in debtLines(s)) ...[
                const SizedBox(height: 8),
                Text(line),
              ],
            ],
            if (s != null && s.extra > 0 && s.extraUntil != null) ...[
              const SizedBox(height: 8),
              Text(
                t(s.extraUsable ? 'plan_extra' : 'plan_extra_wait')
                    .replaceAll('{n}', '${s.extra}')
                    .replaceAll('{d}', planDate(s.extraUntil!)),
                key: const ValueKey('plan_extra'),
              ),
            ],
            if (line != null) ...[
              const SizedBox(height: 8),
              Text(
                line,
                style: trouble
                    ? TextStyle(color: theme.colorScheme.error)
                    : null,
              ),
              if (trouble)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton.tonal(
                    key: const ValueKey('plan_fix'),
                    onPressed: openSubscriptions,
                    child: Text(t('plan_fix_payment')),
                  ),
                ),
            ],
            if (offline && !loading) ...[
              const SizedBox(height: 8),
              Text(t('plan_offline')),
            ],
            if (s?.subscribed == true) ...[
              const SizedBox(height: 8),
              Text(
                [t('plan_minute_help'), ?overHelp(s)].join('\n'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String? _subLine(PlanState s, Subscription sub) {
    final key = switch (sub.state) {
      'in_grace_period' when s.subscribed => 'plan_sub_grace',
      'on_hold' => 'plan_sub_hold',
      'pending' => 'plan_pending',
      _ when !s.subscribed => null,
      _ when sub.product == plusTermProductId => 'plan_sub_once',
      _ when !sub.autoRenew => 'plan_sub_ends',
      _ => sub.trial ? 'plan_sub_trial' : 'plan_sub_renews',
    };
    return key == null
        ? null
        : t(key)
              .replaceAll('{plan}', planName(s))
              .replaceAll('{d}', planDate(sub.expiresAt));
  }
}

/// Extra minutes in a few sizes, each for one price, once: when they are
/// used and when they end stand before the buttons.
class _PackCard extends StatelessWidget {
  const _PackCard({
    required this.days,
    required this.offers,
    required this.onBuy,
  });
  final int days;
  final List<PackOffer> offers;
  final void Function(PackOffer offer)? onBuy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final until = DateTime.now().add(Duration(days: days));
    return Card.outlined(
      key: const ValueKey('pack_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('more_title'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              t('more_desc').replaceAll('{d}', planDate(until)),
              key: const ValueKey('pack_desc'),
            ),
            for (final o in offers) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                key: ValueKey('pack_buy_${o.minutes}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: onBuy == null ? null : () => onBuy!(o),
                child: Text(
                  t('more_buy')
                      .replaceAll('{n}', '${o.minutes}')
                      .replaceAll('{p}', o.price),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _feature(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.check, size: 20, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 8),
      Expanded(child: Text(text)),
    ],
  ),
);

/// The day the launch price ends. No countdown: a date says it.
class _LaunchNote extends StatelessWidget {
  const _LaunchNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('plan_launch'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.event_outlined, color: scheme.onTertiaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: scheme.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// One plan to pick: who it is for, what is charged, what follows after a
/// launch price, and what is in it.
/// What plan [tier] includes, in short lines. [hasPlus]: Plus stands next to
/// it, so Premium lists only what it adds.
List<String> planFeatures(PlanTier tier, PlanState? s, {bool hasPlus = false}) {
  final premium = tier == PlanTier.premium;
  final online = s?.listenOffered ?? false;
  final minutes = premium ? s?.proMinutes : s?.plusMinutes;
  final ai = [
    t('plan_row_ai'),
    if (minutes != null && minutes > 0)
      t('plan_month_min').replaceAll('{n}', '$minutes'),
  ].join(' · ');
  return [
    if (premium && hasPlus) ...[
      t('plan_f_all').replaceAll('{plan}', t('plan_name_plus')),
      if (minutes != s?.plusMinutes) ai,
      if (online) t('plan_f_translate'),
    ] else ...[
      if (online) t('plan_f_online'),
      if (online) t(premium ? 'plan_f_translate' : 'plan_f_translate_device'),
      t('plan_f_short'),
      ai,
      t('plan_f_devices').replaceAll('{n}', '5'),
      t('plan_row_mark'),
    ],
    if (premium) ...[t('plan_f_full'), t('plan_f_logic'), t('plan_row_live')],
  ];
}

class _TierCard extends StatelessWidget {
  const _TierCard({
    required this.offer,
    required this.state,
    required this.hasPlus,
    required this.saving,
    required this.selected,
    required this.onTap,
  });
  final PlanOffer offer;
  final PlanState? state;

  /// Plus is there to compare with, so Premium lists only what it adds.
  final bool hasPlus;
  final int saving;
  final bool selected;

  /// Null when there is nothing else to pick.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final o = offer;
    final yearly = o.period != PlanPeriod.monthly;
    final perMonth = NumberFormat.simpleCurrency(
      locale: localeOf(Settings.instance.effectiveUiLang).toLanguageTag(),
      name: o.currency,
    ).format(o.perMonth / 1e6);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Card(
        key: ValueKey('plan_card_${o.tier.name}'),
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (onTap != null) ...[
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tierName(o.tier),
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            t(
                              o.tier == PlanTier.plus
                                  ? 'plan_for_plus'
                                  : 'plan_for_pro',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // What is charged is the largest; the monthly share of a
                // year's price stays small.
                Text(
                  t(
                    o.once
                        ? 'plan_for_3y'
                        : yearly
                        ? 'plan_a_year'
                        : 'plan_a_month',
                  ).replaceAll('{p}', o.price),
                  key: ValueKey('plan_price_${o.tier.name}'),
                  style: theme.textTheme.titleLarge,
                ),
                if (o.launch)
                  Text(
                    t(yearly ? 'plan_then_year' : 'plan_then_month')
                        .replaceAll('{n}', '${o.introCount}')
                        .replaceAll('{q}', o.laterPrice!),
                    key: ValueKey('plan_later_${o.tier.name}'),
                    style: theme.textTheme.bodyLarge,
                  ),
                if (yearly)
                  Text(
                    [
                      t('plan_a_month').replaceAll('{p}', perMonth),
                      if (saving > 0)
                        t('plan_save').replaceAll('{n}', '$saving'),
                    ].join(' · '),
                    style: quiet,
                  ),
                const SizedBox(height: 6),
                for (final f in planFeatures(
                  offer.tier,
                  state,
                  hasPlus: hasPlus,
                ))
                  _feature(context, f),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// In place of a part of the report that only Premium includes.
class PremiumPartCard extends StatelessWidget {
  const PremiumPartCard({super.key});

  @override
  Widget build(BuildContext context) => Card(
    key: const ValueKey('premium_part'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('limit_premium'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          _feature(context, t('plan_f_full')),
          _feature(context, t('plan_f_logic')),
          const SizedBox(height: 12),
          FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => openPlans(context, 'report'),
            child: Text(t('plan_see')),
          ),
        ],
      ),
    ),
  );
}

/// In place of a report that waits for AI minutes: says the transcript is
/// there, and offers the plans, or the report once there are minutes.
class ReportWaitsCard extends StatelessWidget {
  const ReportWaitsCard({super.key, required this.onWrite});
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) {
      final out = Account.instance.outOfMinutes;
      final launch = out && !Account.instance.isSubscribed
          ? launchLine()
          : null;
      final theme = Theme.of(context);
      return Card(
        key: const ValueKey('report_waits'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('plan_wait_title'), style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                t(
                  !out
                      ? 'plan_wait_ready'
                      : Account.instance.isSubscribed
                      ? 'plan_wait_body'
                      : 'plan_wait_pro',
                ),
              ),
              if (launch != null) ...[
                const SizedBox(height: 8),
                Text(launch, key: const ValueKey('wait_launch')),
              ],
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: out ? () => openPlans(context, 'report') : onWrite,
                child: Text(t(out ? 'plan_see' : 'plan_write_report')),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The commercial edition's "AI" page in Settings.
List<Widget> planSettings(BuildContext context) => [
  ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) => Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        key: const ValueKey('open_plans'),
        leading: const Icon(Icons.workspace_premium_outlined),
        title: Text(planSummary()),
        subtitle: Text(
          t(
            Account.instance.isSubscribed
                ? 'plan_minute_help'
                : 'plan_free_now',
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPlans(context, 'settings'),
      ),
    ),
  ),
  ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) => SwitchListTile(
      key: const ValueKey('share_counts'),
      contentPadding: EdgeInsets.zero,
      title: Text(t('share_counts')),
      subtitle: Text(t('share_counts_desc')),
      value: Account.instance.shareCounts,
      onChanged: Account.instance.setShareCounts,
    ),
  ),
  const ImproveTile(),
  ListenableBuilder(
    listenable: Reminders.instance,
    builder: (context, _) => SwitchListTile(
      key: const ValueKey('habit_reminders'),
      contentPadding: EdgeInsets.zero,
      title: Text(t('rem_setting')),
      subtitle: Text(t('rem_setting_desc')),
      value: Reminders.instance.on,
      onChanged: Reminders.instance.setOn,
    ),
  ),
  ListTile(
    key: const ValueKey('server_delete'),
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.delete_outline),
    title: Text(t('server_delete')),
    subtitle: Text(t('server_delete_desc')),
    onTap: () => _deleteServerData(context),
  ),
];

Future<void> _deleteServerData(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(t('server_delete')),
      content: Text(t('server_delete_ask')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(t('cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(t('delete')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  String note;
  try {
    // What was shared goes too; it is kept apart from the install.
    await Improve.instance.takeBack();
    await Account.instance.deleteData();
    note = t('server_deleted');
  } catch (e) {
    note = friendlyError('$e');
  }
  messenger.showSnackBar(SnackBar(content: Text(note)));
}

/// Starts the account and the store with the app. Failing to reach either
/// changes nothing for recording and transcription.
Future<void> startCommerce() async {
  await Account.instance.load();
  // The plan decides who transcribes and translates.
  applyTranslateEngine();
  Account.instance.addListener(applyTranslateEngine);
  await Improve.instance.load();
  unawaited(() async {
    await Account.instance.refreshIfOld();
    await Improve.instance.sync();
    if (isAndroid) await Billing.instance.start();
  }());
}
