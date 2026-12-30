/// What is missing for the app to work as set up, offline (on-device
/// packs) or with online AI (keys, network, limits), and what to do about
/// each one. The home screen and the record setup show these as tips with
/// a button that goes straight to the fix.
library;

import '../l10n.dart';
import '../screens/language_packs_screen.dart';
import '../screens/meeting_lang_picker.dart';
import 'live_stt.dart';
import 'local_speech.dart';
import 'storage_guard.dart';
import 'usage.dart';

/// Where a tip's button leads.
enum TipAction {
  /// Download the tip's pack now (asks first on mobile data).
  downloadPack,

  /// The language packs screen.
  openPacks,

  /// The phone's storage settings, to free space.
  openStorage,

  /// Settings > AI & account (keys, plan, limits).
  openAi,

  /// Switch live transcription to on device.
  useOffline,

  /// The plans (commercial edition).
  openPlans,

  /// The subscription in Google Play, to change the payment.
  fixPayment,
}

/// One thing missing, in plain words, with the way to fix it.
class ReadyTip {
  const ReadyTip({
    required this.id,
    required this.title,
    required this.body,
    this.warn = true,
    this.action,
    this.actionLabel,
    this.second,
    this.secondLabel,
    this.pack,
    this.progress,
    this.once = false,
  });

  /// Stable id: a tip the user put off stays hidden for a day.
  final String id;
  final String title;
  final String body;

  /// Something stops working (else it is only for information).
  final bool warn;
  final TipAction? action;
  final String? actionLabel;
  final TipAction? second;
  final String? secondLabel;

  /// The pack a pack tip is about.
  final LocalPack? pack;

  /// 0-1 while [pack] downloads.
  final double? progress;

  /// Said once: put off or followed, this id does not come back.
  final bool once;
}

/// What the app knows right now, gathered by the caller so [readyTips]
/// stays a plain function.
class ReadyState {
  const ReadyState({
    required this.liveStt,
    required this.isFree,
    required this.langs,
    this.installed = const {},
    this.downloading = const {},
    this.packErrors = const {},
    this.freeBytes,
    this.online = true,
    this.llmChain = const [],
    this.sttKey = true,
    this.cloudLive,
    this.freeLeft = 1,
    this.budget = 0,
    this.spent = 0,
    this.creditOut = const [],
    this.chosenLlm = '',
    this.failing = const {},
    this.planOut = false,
    this.planFree = false,
    this.planReset,
    this.planLeft,
    this.packsOn = false,
    this.payUntil,
    this.payHold = false,
    this.payPlan = '',
  });

  /// Live transcription choice: local, gemini, assemblyai, soniox or off.
  final String liveStt;
  final bool isFree;

  /// Meeting languages the user records in (codes or mixes).
  final List<String> langs;
  final Set<String> installed;
  final Map<String, double> downloading;
  final Map<String, String> packErrors;

  /// Free space on the phone; null when unknown.
  final int? freeBytes;
  final bool online;

  /// Analysis AIs that have a key, in the order they are tried.
  final List<String> llmChain;

  /// Whether the after-meeting transcription service has a key.
  final bool sttKey;

  /// Online live service that has a key, if any.
  final String? cloudLive;

  /// Free Gemini requests left today (free plan).
  final int freeLeft;

  /// Monthly budget (0 = none) and what this month used, USD.
  final double budget;
  final double spent;

  /// Providers whose prepaid credit is used up.
  final List<String> creditOut;

  /// The analysis AI the user picked.
  final String chosenLlm;

  /// AIs that just failed for a lasting reason (key, credit, quota).
  final Set<String> failing;

  /// No AI minutes left in the plan (commercial edition).
  final bool planOut;

  /// No subscription, so no AI (commercial edition).
  final bool planFree;

  /// The day new minutes come, as shown to the user.
  final String? planReset;

  /// AI minutes left, when few are (commercial edition).
  final int? planLeft;

  /// Extra minutes are on sale to this customer (commercial edition).
  final bool packsOn;

  /// Google Play could not take the payment and Pro works until this day,
  /// as shown to the user (commercial edition).
  final String? payUntil;

  /// The plan stopped because the payment kept failing (commercial edition).
  final bool payHold;

  /// The plan the payment is for, as the customer knows it.
  final String payPlan;
}

/// Space a pack needs while it downloads and unpacks: the archive, the
/// unpacked files and the reserve kept for recordings.
int packNeedsBytes(LocalPack p) =>
    p.downloadBytes + p.diskMb * 1000 * 1000 + storageReserveBytes;

String _mb(int bytes) => '${(bytes / 1e6).round()}';

/// The tips for [s], the ones that stop something first.
List<ReadyTip> readyTips(ReadyState s) {
  final out = <ReadyTip>[];
  if (s.payHold || s.payUntil != null) {
    // Two ids: put off while the plan still works, it is said again once it stops.
    final hold = s.payHold;
    out.add(
      ReadyTip(
        id: hold ? 'pay_hold' : 'pay_grace',
        title: t(hold ? 'tip_pay_hold' : 'tip_pay_grace')
            .replaceAll('{plan}', s.payPlan),
        body: t(hold ? 'tip_pay_hold_desc' : 'tip_pay_grace_desc')
            .replaceAll('{plan}', s.payPlan)
            .replaceAll('{d}', s.payUntil ?? ''),
        action: TipAction.fixPayment,
        actionLabel: t('plan_fix_payment'),
      ),
    );
  }
  final offline = s.liveStt == 'local';
  final cloudLive = {'gemini', 'assemblyai', 'soniox'}.contains(s.liveStt);
  final packs = suggestedPacks(s.langs, s.installed);
  final missing = [
    for (final e in packs.entries)
      if (!s.installed.contains(e.key.id)) e,
  ];
  // A pack covers every language the user records in.
  final allPacks = missing.isEmpty && packs.isNotEmpty;

  if (offline) {
    // Packs to get: one tip for the first, the others behind "Other packs".
    final toGet = [
      for (final e in missing)
        if (!s.downloading.containsKey(e.key.id) &&
            !s.packErrors.containsKey(e.key.id))
          e.key.id,
    ];
    for (final MapEntry(key: p, value: langs) in missing) {
      final names = langs.map(meetingLangName).join(', ');
      final mb = _mb(p.downloadBytes);
      if (s.downloading[p.id] case final f?) {
        out.add(
          ReadyTip(
            id: 'pack_dl_${p.id}',
            warn: false,
            title: t('tip_pack_dl').replaceAll('{x}', p.name),
            body: t('tip_pack_dl_desc'),
            action: TipAction.openPacks,
            actionLabel: t('tip_view'),
            pack: p,
            progress: f,
          ),
        );
      } else if (s.packErrors.containsKey(p.id)) {
        out.add(
          ReadyTip(
            id: 'pack_err_${p.id}',
            title: t('tip_pack_err').replaceAll('{x}', p.name),
            body: t('tip_pack_err_desc'),
            action: TipAction.downloadPack,
            actionLabel: t('tip_retry'),
            pack: p,
          ),
        );
      } else if (s.freeBytes != null && s.freeBytes! < packNeedsBytes(p)) {
        out.add(
          ReadyTip(
            id: 'pack_space_${p.id}',
            title: t('tip_pack_space').replaceAll('{x}', p.name),
            body: t('tip_pack_space_desc')
                .replaceAll('{need}', _mb(packNeedsBytes(p)))
                .replaceAll('{free}', _mb(s.freeBytes!)),
            action: TipAction.openStorage,
            actionLabel: t('tip_open_storage'),
            second: TipAction.openPacks,
            secondLabel: t('tip_view'),
            pack: p,
          ),
        );
      } else if (p.id == toGet.first) {
        out.add(
          ReadyTip(
            id: 'pack_need_${p.id}',
            title: t('tip_pack_need').replaceAll('{x}', names),
            body: [
              t('tip_pack_need_desc')
                  .replaceAll('{x}', p.name)
                  .replaceAll('{mb}', mb),
              s.cloudLive != null
                  ? t('tip_pack_meanwhile')
                        .replaceAll('{p}', liveLabel(s.cloudLive!))
                  : t('tip_pack_meanwhile_none'),
              if (toGet.length > 1)
                t('tip_pack_more').replaceAll('{n}', '${toGet.length - 1}'),
            ].join(' '),
            action: TipAction.downloadPack,
            actionLabel: t('tip_download').replaceAll('{mb}', mb),
            second: TipAction.openPacks,
            secondLabel: t('tip_other_packs'),
            pack: p,
          ),
        );
      }
    }
  }

  // A PC runs the most accurate pack while the meeting goes on, so there it
  // is worth a tip once the light ones do their work. Never fetched unasked.
  if (offline && allPacks && LocalPacks.onWindows) {
    final ram = LocalPacks.ramMb;
    for (final p in offeredPacks) {
      final langs = s.langs.where(p.covers);
      if (!p.demanding ||
          langs.isEmpty ||
          s.installed.contains(p.id) ||
          s.downloading.containsKey(p.id) ||
          ram == null ||
          ram < p.minRamMb ||
          (s.freeBytes ?? packNeedsBytes(p)) < packNeedsBytes(p)) {
        continue;
      }
      final mb = _mb(p.downloadBytes);
      out.add(
        ReadyTip(
          id: 'pack_better_${p.id}',
          warn: false,
          title: t('tip_better'),
          body: t('tip_better_desc')
              .replaceAll('{x}', p.name)
              .replaceAll('{l}', langs.map(meetingLangName).join(', '))
              .replaceAll('{mb}', mb),
          action: TipAction.downloadPack,
          actionLabel: t('tip_download').replaceAll('{mb}', mb),
          second: TipAction.openPacks,
          secondLabel: t('tip_other_packs'),
          pack: p,
        ),
      );
    }
  }

  if (!s.online) {
    if (cloudLive && !allPacks) {
      out.add(
        ReadyTip(
          id: 'net_ai',
          title: t('tip_net_ai'),
          body: t('tip_net_ai_nopack'),
          action: TipAction.openPacks,
          actionLabel: t('tip_view'),
        ),
      );
    } else if (cloudLive) {
      out.add(
        ReadyTip(
          id: 'net_ai',
          title: t('tip_net_ai'),
          body: t('tip_net_ai_pack'),
          action: TipAction.useOffline,
          actionLabel: t('tip_use_offline'),
        ),
      );
    } else {
      out.add(
        ReadyTip(
          id: 'net_off',
          warn: false,
          title: t('tip_net_off'),
          body: t(
            offline && allPacks ? 'tip_net_off_local' : 'tip_net_off_desc',
          ),
        ),
      );
    }
  }

  if (cloudLive && s.cloudLive == null) {
    out.add(
      ReadyTip(
        id: 'live_key',
        title: t('tip_live_key'),
        body: t('tip_live_key_desc').replaceAll('{p}', liveLabel(s.liveStt)),
        action: TipAction.openAi,
        actionLabel: t('tip_add_key'),
        second: TipAction.useOffline,
        secondLabel: t('tip_use_offline'),
      ),
    );
  }
  if (!offline && !s.sttKey && !allPacks) {
    out.add(
      ReadyTip(
        id: 'stt_key',
        title: t('tip_stt_key'),
        body: t('tip_stt_key_desc'),
        action: TipAction.openAi,
        actionLabel: t('tip_add_key'),
        second: TipAction.useOffline,
        secondLabel: t('tip_use_offline'),
      ),
    );
  }
  // On hold there is a plan to repair, not one to buy.
  if (s.planOut && !s.payHold) {
    final buy = s.packsOn && s.planReset != null;
    out.add(
      ReadyTip(
        id: 'plan_out',
        title: t(s.planFree ? 'tip_plan_pro' : 'tip_plan_out'),
        body: t(
          s.planFree
              ? 'tip_plan_pro_desc'
              : buy
              ? 'tip_plan_out_pack'
              : 'tip_plan_out_desc',
        ).replaceAll('{d}', s.planReset ?? ''),
        action: TipAction.openPlans,
        actionLabel: t(buy ? 'plan_more' : 'plan_see'),
      ),
    );
  } else if (s.planLeft != null && s.packsOn && s.planReset != null) {
    out.add(
      ReadyTip(
        // Once for each month's minutes.
        id: 'plan_low_${s.planReset}',
        warn: false,
        once: true,
        title: t('tip_plan_low').replaceAll('{n}', '${s.planLeft}'),
        body: t('tip_plan_low_desc').replaceAll('{d}', s.planReset!),
        action: TipAction.openPlans,
        actionLabel: t('plan_more'),
      ),
    );
  }
  if (s.llmChain.isEmpty) {
    out.add(
      ReadyTip(
        id: 'ai_key',
        title: t('tip_ai_key'),
        body: t('tip_ai_key_desc'),
        action: TipAction.openAi,
        actionLabel: t('tip_add_key'),
      ),
    );
  } else {
    if (s.isFree && s.freeLeft <= 0) {
      out.add(
        ReadyTip(
          id: 'free_out',
          title: t('tip_free_out'),
          body: t('tip_free_out_desc'),
          action: TipAction.openAi,
          actionLabel: t('tip_open_ai'),
        ),
      );
    }
    if (!s.isFree && s.budget > 0 && s.spent >= s.budget) {
      out.add(
        ReadyTip(
          id: 'budget_out',
          title: t('tip_budget_out'),
          body: t('tip_budget_out_desc'),
          action: TipAction.openAi,
          actionLabel: t('tip_open_ai'),
        ),
      );
    }
    for (final p in s.creditOut) {
      out.add(
        ReadyTip(
          id: 'credit_$p',
          title: t('tip_credit_out').replaceAll('{p}', providerLabel(p)),
          body: t('tip_credit_out_desc').replaceAll('{p}', providerLabel(p)),
          action: TipAction.openAi,
          actionLabel: t('tip_open_ai'),
        ),
      );
    }
    if (s.failing.contains(s.chosenLlm)) {
      final spare = s.llmChain
          .where((p) => p != s.chosenLlm && !s.failing.contains(p))
          .firstOrNull;
      out.add(
        ReadyTip(
          id: 'ai_fail_${s.chosenLlm}',
          title: t('tip_ai_fail').replaceAll('{p}', providerLabel(s.chosenLlm)),
          body: spare != null
              ? t('tip_ai_fail_spare').replaceAll('{p}', providerLabel(spare))
              : t('tip_ai_fail_none'),
          action: TipAction.openAi,
          actionLabel: t('tip_check_key'),
        ),
      );
    }
  }
  // What stops something first; the rest keep their order.
  return [...out.where((e) => e.warn), ...out.where((e) => !e.warn)];
}
