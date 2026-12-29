/// The plan, the AI minutes left and the subscription (commercial
/// edition). Patterns from the UI-UX catalogue v7.35:
/// ho-hop-ghi-am-ai/goi-tra-phi-minh-bach (year or month, a clear price,
/// the date of the first charge, restore), kiem-tien/tuong-phi-sau-khi-
/// thay-ket-qua (the offer comes after the customer's own result, with a
/// free way on), kiem-tien/huy-goi-ba-buoc-khong-giau-nut (cancelling is
/// never hidden) and kiem-tien/the-hong-goi-van-con-sau-ngay (a failed
/// payment says how long Pro still works).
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
import '../services/billing.dart';
import '../services/improve.dart';
import '../services/reminders.dart';
import '../settings.dart';
import 'improve_screen.dart';
import 'legal_screen.dart';
import 'widgets.dart';

/// Opens the plans; [from] says where the customer was (quota, settings,
/// report or ready), for the anonymous counts.
Future<void> openPlans(BuildContext context, String from) {
  Account.instance.count('gss_paywall_view', from);
  return Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const PlansScreen()));
}

String planDate(DateTime d) => DateFormat.yMMMd(
  localeOf(Settings.instance.effectiveUiLang).toLanguageTag(),
).format(d);

/// "Pro · 540 of 600 AI minutes left" or "Free", for the settings menu.
String planSummary() {
  final s = Account.instance.state;
  if (s == null || !s.pro) return t('plan_name_free');
  final extra = s.extraUsable && s.extra > 0
      ? ' ${t('plan_extra_short').replaceAll('{n}', '${s.extra}')}'
      : '';
  return '${t('plan_name_pro')} · ${_left(s)}$extra';
}

/// The month's minutes; the extra ones are told apart, as they end on
/// another day.
String _left(PlanState s) =>
    t('plan_left')
        .replaceAll('{n}', '${s.monthLeft}')
        .replaceAll('{m}', '${s.limit}');

/// Where Google Play lets the customer cancel or fix the payment.
final _playSubscriptions = Uri.parse(
  'https://play.google.com/store/account/subscriptions'
  '?sku=$proProductId&package=com.gsslabs.meetnote',
);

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
      offers = await Billing.instance.offers();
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
    setState(() {
      _busy = false;
      _note = switch (r) {
        BuyResult.done => t('plan_ok'),
        BuyResult.pending => t('plan_pending'),
        BuyResult.packDone => t(
          'more_ok',
        ).replaceAll('{n}', '${Billing.instance.packAdded}'),
        BuyResult.packPending => t('more_pending'),
        BuyResult.cancelled => null,
        BuyResult.nothing => t('plan_nothing'),
        BuyResult.unchecked => t('plan_unchecked'),
        BuyResult.failed => t('plan_failed'),
      };
    });
  }

  Future<void> _buy(PlanOffer o) => _pay(() => Billing.instance.buy(o));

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
                if (s == null || !s.pro) ..._forFree(context, s),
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
              ],
            );
          },
        ),
      ),
    ),
  );

  List<Widget> _forFree(BuildContext context, PlanState? s) {
    final theme = Theme.of(context);
    final offers = _offers ?? const <PlanOffer>[];
    final picked = offers.where((o) => o.period == _period).firstOrNull;
    return [
      if (s != null) ...[_Compare(s), const SizedBox(height: 16)],
      if (s != null && !s.sales)
        Text(t('plan_sales_off'))
      else if (_loading)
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
        for (final o in offers.reversed)
          _OfferTile(
            offer: o,
            saving: _saving(o, offers),
            selected: o.period == _period,
            onTap: () => setState(() => _period = o.period),
          ),
        const SizedBox(height: 8),
        Text(_terms(picked), key: const ValueKey('plan_terms')),
        if (picked.trialDays > 0 && s != null) ...[
          const SizedBox(height: 4),
          Text(
            t('plan_trial_min').replaceAll('{n}', '${s.trialMinutes}'),
            key: const ValueKey('plan_trial_min'),
          ),
        ],
        const SizedBox(height: 4),
        Text(
          t('plan_renew_note'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('plan_buy'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _busy ? null : () => _buy(picked),
          child: Text(
            picked.trialDays > 0
                ? t('plan_start_trial').replaceAll('{n}', '${picked.trialDays}')
                : t('plan_subscribe'),
          ),
        ),
      ],
      const SizedBox(height: 4),
      TextButton(
        key: const ValueKey('plan_stay'),
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => Navigator.of(context).maybePop(),
        child: Text(t('plan_stay_free')),
      ),
    ];
  }

  /// What is charged and when, before the button.
  String _terms(PlanOffer o) {
    final per = o.period == PlanPeriod.yearly ? 'year' : 'month';
    if (o.trialDays == 0) {
      return t('plan_pay_$per').replaceAll('{p}', o.price);
    }
    final first = DateTime.now().add(Duration(days: o.trialDays));
    return t('plan_trial_$per')
        .replaceAll('{n}', '${o.trialDays}')
        .replaceAll('{p}', o.price)
        .replaceAll('{d}', planDate(first));
  }

  /// How much less a month costs than with the monthly plan, in percent.
  static int _saving(PlanOffer o, List<PlanOffer> all) {
    final m = all.where((e) => e.period == PlanPeriod.monthly).firstOrNull;
    if (o.period == PlanPeriod.monthly ||
        m == null ||
        m.micros <= 0 ||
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
      if (s?.subscription != null)
        row(
          'plan_manage',
          Icons.open_in_new,
          t('plan_manage'),
          openSubscriptions,
        ),
      if (s == null || !s.pro)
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
    launchUrl(_playSubscriptions, mode: LaunchMode.externalApplication);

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
              t(s?.pro == true ? 'plan_name_pro' : 'plan_name_free'),
              style: theme.textTheme.titleLarge,
            ),
            if (s?.pro != true) ...[
              const SizedBox(height: 8),
              Text(t('plan_free_now')),
            ] else if (s != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: s.limit == 0 ? 0 : s.monthLeft / s.limit,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 8),
              Text(_left(s), style: theme.textTheme.titleMedium),
              if (s.resetsAt case final d?)
                Text(t('plan_resets').replaceAll('{d}', planDate(d))),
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
            if (s?.pro == true) ...[
              const SizedBox(height: 8),
              Text(
                t('plan_minute_help'),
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
      'in_grace_period' when s.pro => 'plan_sub_grace',
      'on_hold' => 'plan_sub_hold',
      'pending' => 'plan_pending',
      _ when !s.pro => null,
      _ when !sub.autoRenew => 'plan_sub_ends',
      _ => sub.trial ? 'plan_sub_trial' : 'plan_sub_renews',
    };
    return key == null
        ? null
        : t(key).replaceAll('{d}', planDate(sub.expiresAt));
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

/// Free and Pro measured with the same lines.
class _Compare extends StatelessWidget {
  const _Compare(this.s);
  final PlanState s;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = [
      (t('plan_row_record'), t('plan_unlimited'), t('plan_unlimited')),
      (
        t('plan_row_ai'),
        '–',
        t('plan_month_min').replaceAll('{n}', '${s.proMinutes}'),
      ),
      (t('plan_row_live'), '–', '✓'),
      (t('plan_row_devices'), '1', '5'),
      (t('plan_row_mark'), '–', '✓'),
    ];
    Widget cell(String text, {TextStyle? style, bool end = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Text(
        text,
        style: style,
        textAlign: end ? TextAlign.center : TextAlign.start,
      ),
    );
    final head = theme.textTheme.titleSmall;
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(1.2),
        2: FlexColumnWidth(1.2),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
        horizontalInside: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      children: [
        TableRow(
          children: [
            const SizedBox(),
            cell(t('plan_name_free'), style: head, end: true),
            cell(t('plan_name_pro'), style: head, end: true),
          ],
        ),
        for (final (what, free, pro) in rows)
          TableRow(
            children: [cell(what), cell(free, end: true), cell(pro, end: true)],
          ),
      ],
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({
    required this.offer,
    required this.saving,
    required this.selected,
    required this.onTap,
  });
  final PlanOffer offer;
  final int saving;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final yearly = offer.period == PlanPeriod.yearly;
    final perMonth = NumberFormat.simpleCurrency(
      locale: localeOf(Settings.instance.effectiveUiLang).toLanguageTag(),
      name: offer.currency,
    ).format(offer.perMonth / 1e6);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Card(
        key: ValueKey('plan_${offer.period.name}'),
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: ListTile(
          onTap: onTap,
          leading: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(
            [
              t(yearly ? 'plan_yearly' : 'plan_monthly'),
              if (saving > 0) t('plan_save').replaceAll('{n}', '$saving'),
            ].join(' · '),
          ),
          subtitle: Text(
            yearly
                ? '${t('plan_a_year').replaceAll('{p}', offer.price)}'
                      ' (${t('plan_a_month').replaceAll('{p}', perMonth)})'
                : t('plan_a_month').replaceAll('{p}', offer.price),
          ),
        ),
      ),
    );
  }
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
                      : Account.instance.isPro
                      ? 'plan_wait_body'
                      : 'plan_wait_pro',
                ),
              ),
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
          t(Account.instance.isPro ? 'plan_minute_help' : 'plan_free_now'),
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
  await Improve.instance.load();
  unawaited(() async {
    await Account.instance.refreshIfOld();
    await Improve.instance.sync();
    if (isAndroid) await Billing.instance.start();
  }());
}
