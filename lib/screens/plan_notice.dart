/// Commercial edition: tells the customer when their plan changed, however it
/// did (bought, moved up, ended, put right), and what that means for the next
/// meeting.
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../legal.dart';
import '../services/account.dart';
import '../services/billing.dart' show PlanTier;
import 'plans_screen.dart';
import 'recording_host.dart';

class PlanNotice {
  PlanNotice._();
  static final instance = PlanNotice._();

  /// The plan the customer was last told about.
  static const seenKey = 'planTold';

  GlobalKey<NavigatorState>? _nav;
  bool _showing = false;

  void attach(GlobalKey<NavigatorState> nav) {
    if (_nav == null) {
      Account.instance.addListener(check);
      // Not over a recording on the screen: said once it is out of the way.
      RecordingHost.instance.addListener(check);
    }
    _nav = nav;
    WidgetsBinding.instance.addPostFrameCallback((_) => check());
  }

  Future<void> check() async {
    if (_showing || Account.instance.state == null) return;
    _showing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      // The plan can change again while the notice is open.
      while (true) {
        final s = Account.instance.state;
        if (s == null) return;
        final told = prefs.getString(seenKey);
        if (told == s.plan) return;
        final context = _nav?.currentContext;
        if (told != null) {
          if (!legalAccepted() ||
              RecordingHost.instance.visible ||
              context == null ||
              !context.mounted) {
            return;
          }
          await showDialog<void>(
            context: context,
            builder: (_) => PlanNoticeDialog(state: s),
          );
        }
        await prefs.setString(seenKey, s.plan);
      }
    } finally {
      _showing = false;
    }
  }
}

class PlanNoticeDialog extends StatelessWidget {
  const PlanNoticeDialog({super.key, required this.state});
  final PlanState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final paid = s.subscribed;
    return AlertDialog(
      key: const ValueKey('plan_notice'),
      scrollable: true,
      title: Text(
        t('plan_now')
            .replaceAll('{plan}', paid ? planName(s) : t('plan_name_free')),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(t(paid ? 'plan_now_paid' : 'plan_now_free')),
          if (paid)
            for (final f in planFeatures(
              s.premium ? PlanTier.premium : PlanTier.plus,
              s,
            ))
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  const Icon(Icons.check, size: 20),
                  Expanded(child: Text(f)),
                ],
              ),
          if (RecordingHost.instance.active) Text(t('plan_now_running')),
        ],
      ),
      actions: [
        if (!paid)
          TextButton(
            onPressed: () {
              final nav = Navigator.of(context)..pop();
              nav.push<void>(
                MaterialPageRoute(builder: (_) => const PlansScreen()),
              );
            },
            child: Text(t('plan_see')),
          ),
        FilledButton(
          key: const ValueKey('plan_notice_ok'),
          onPressed: () => Navigator.pop(context),
          child: Text(t('ok')),
        ),
      ],
    );
  }
}
