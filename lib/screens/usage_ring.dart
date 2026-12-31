/// Commercial edition: how much of the plan's minutes is used, as a small
/// ring in the title bar. A tap shows the numbers.
library;

import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/account.dart';
import 'plans_screen.dart';

/// Nothing without a plan: there is no allowance to show then.
class UsageRing extends StatelessWidget {
  const UsageRing({super.key});

  @override
  Widget build(BuildContext context) {
    if (!isPlayEdition) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Account.instance,
      builder: (context, _) {
        final s = Account.instance.state;
        if (s == null || !s.subscribed) return const SizedBox.shrink();
        return IconButton(
          key: const ValueKey('usage_ring'),
          visualDensity: VisualDensity.compact,
          tooltip: '${t('usage_title')}: ${usedText(s)}',
          icon: _Ring(share: s.usedShare, size: 22, stroke: 3.5),
          onPressed: () => _open(context),
        );
      },
    );
  }

  static Future<void> _open(BuildContext context) {
    Account.instance.refreshIfOld(const Duration(minutes: 1));
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const UsageSheet(),
    );
  }
}

/// Never 100% while something is left, nor 0% once something is used.
String usedText(PlanState s) {
  final share = s.usedShare;
  final n = share <= 0
      ? 0
      : share >= 1
      ? 100
      : (share * 100).round().clamp(1, 99);
  return t('usage_used').replaceAll('{n}', '$n');
}

class _Ring extends StatelessWidget {
  const _Ring({required this.share, required this.size, required this.stroke});
  final double share;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      // The number is said next to it.
      child: ExcludeSemantics(
        child: CircularProgressIndicator(
          value: share,
          strokeWidth: stroke,
          strokeAlign: CircularProgressIndicator.strokeAlignInside,
          color: share >= .9 ? scheme.error : scheme.primary,
          backgroundColor: scheme.outlineVariant,
        ),
      ),
    );
  }
}

class UsageSheet extends StatelessWidget {
  const UsageSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: ListenableBuilder(
          listenable: Account.instance,
          builder: (context, _) {
            final s = Account.instance.state;
            if (s == null || !s.subscribed) return Text(t('plan_name_free'));
            final small = theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            );
            return Column(
              key: const ValueKey('usage_sheet'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 16,
                  children: [
                    _Ring(share: s.usedShare, size: 56, stroke: 7),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t('usage_title')} · ${planName(s)}',
                            style: theme.textTheme.bodyMedium,
                          ),
                          Text(usedText(s), style: theme.textTheme.titleLarge),
                        ],
                      ),
                    ),
                  ],
                ),
                Text(planLeft(s), style: theme.textTheme.titleMedium),
                if (s.extraUsable && s.extra > 0 && s.extraUntil != null)
                  Text(
                    t('plan_extra')
                        .replaceAll('{n}', '${s.extra}')
                        .replaceAll('{d}', planDate(s.extraUntil!)),
                  ),
                for (final line in debtLines(s)) Text(line),
                if (s.resetsAt case final d?)
                  Text(t('plan_resets').replaceAll('{d}', planDate(d))),
                if (overHelp(s) case final help?) Text(help, style: small),
                FilledButton.tonal(
                  key: const ValueKey('usage_plans'),
                  onPressed: () {
                    final nav = Navigator.of(context)..pop();
                    openPlans(nav.context, 'quota');
                  },
                  child: Text(t('plan_see')),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
