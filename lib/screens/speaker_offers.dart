/// Commercial edition, Free plan: where the paid plans are offered for
/// their speaker labels. The device tells speakers apart after the meeting;
/// the online service does while people speak. Three places: a line while
/// recording, a card in the transcript, and once a sheet after several
/// corrected labels. Never a promise that the labels are more accurate.
library;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../edition.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/account.dart';
import '../services/billing.dart' show PlanTier;
import '../services/voice_engine.dart';
import 'plans_screen.dart';

class SpeakerOffers {
  SpeakerOffers._();

  /// Until when no card or sheet is shown, in milliseconds.
  static const quietKey = 'speakerOfferQuiet';
  static const fixesKey = 'speakerFixes';
  static const toldKey = 'speakerFixTold';

  /// After "Later", or a look at the plans.
  static const quietFor = Duration(days: 30);

  /// Lines moved to another speaker before the sheet comes, once.
  static const fixesBefore = 5;

  /// Whether a paid plan would label speakers while recording, and can be
  /// bought now.
  static bool get offered {
    final s = Account.instance.state;
    return isPlayEdition &&
        s != null &&
        !s.subscribed &&
        s.sales &&
        s.listenOffered;
  }

  static bool _heardHere(Meeting m) => m.liveStt != 'soniox';

  /// Whether [m] shows what the device does: it found several speakers.
  static bool fits(Meeting m) =>
      offered &&
      m.status == MeetingStatus.done &&
      _heardHere(m) &&
      {for (final s in m.segments) s.speaker}.length > 1;

  static Future<bool> quiet() async {
    final p = await SharedPreferences.getInstance();
    return DateTime.now().millisecondsSinceEpoch < (p.getInt(quietKey) ?? 0);
  }

  static Future<void> hush() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(
      quietKey,
      DateTime.now().add(quietFor).millisecondsSinceEpoch,
    );
  }

  /// The user moved a line of [m] to another speaker.
  static Future<void> corrected(BuildContext context, Meeting m) async {
    if (!offered || !_heardHere(m)) return;
    final p = await SharedPreferences.getInstance();
    if (p.getBool(toldKey) ?? false) return;
    final n = (p.getInt(fixesKey) ?? 0) + 1;
    await p.setInt(fixesKey, n);
    if (n < fixesBefore || await quiet() || !context.mounted) return;
    await p.setBool(toldKey, true);
    await hush();
    if (!context.mounted) return;
    final see = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('speaker_fix_offer'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                t('spk_offer_title'),
                style: Theme.of(c).textTheme.titleMedium,
              ),
              Text(
                t('spk_offer_fix')
                    .replaceAll('{plan}', tierName(PlanTier.plus)),
              ),
              _Buttons(
                onLater: () => Navigator.pop(c, false),
                onSee: () => Navigator.pop(c, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (see == true && context.mounted) await openPlans(context, 'speakers');
  }
}

/// While recording: when the labels come. Only where the device can make
/// them.
class SpeakersLiveNote extends StatefulWidget {
  const SpeakersLiveNote({super.key});

  @override
  State<SpeakersLiveNote> createState() => _SpeakersLiveNoteState();
}

class _SpeakersLiveNoteState extends State<SpeakersLiveNote> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    if (SpeakerOffers.offered) {
      VoiceEngine.instance.modelPresent().then((v) {
        if (mounted && v) setState(() => _show = true);
      }, onError: (Object e) => debugPrint('voice model not found: $e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('speakers_live_note'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Text(
        t('spk_live_note').replaceAll('{plan}', tierName(PlanTier.plus)),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// On top of a transcript whose speakers the device told apart: what each
/// plan does, in a line.
class SpeakerPlansCard extends StatefulWidget {
  const SpeakerPlansCard({super.key, required this.m});
  final Meeting m;

  @override
  State<SpeakerPlansCard> createState() => _SpeakerPlansCardState();
}

class _SpeakerPlansCardState extends State<SpeakerPlansCard> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    SpeakerOffers.quiet().then((q) {
      if (mounted && !q) setState(() => _show = true);
    });
  }

  Future<void> _close({required bool see}) async {
    setState(() => _show = false);
    await SpeakerOffers.hush();
    if (see && mounted) await openPlans(context, 'speakers');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) {
      if (!_show || !SpeakerOffers.fits(widget.m)) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      Widget row(String plan, String what) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: plan, style: theme.textTheme.titleSmall),
            TextSpan(text: '\n$what'),
          ],
        ),
      );
      return Card.outlined(
        key: const ValueKey('speaker_plans'),
        margin: const EdgeInsets.fromLTRB(4, 0, 0, 8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(t('spk_offer_title'), style: theme.textTheme.titleMedium),
              row(t('plan_name_free'), t('spk_plan_free')),
              row(tierName(PlanTier.plus), t('spk_plan_plus')),
              row(
                tierName(PlanTier.premium),
                t('spk_plan_pro').replaceAll('{plan}', tierName(PlanTier.plus)),
              ),
              _Buttons(
                onLater: () => _close(see: false),
                onSee: () => _close(see: true),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.onLater, required this.onSee});
  final VoidCallback onLater;
  final VoidCallback onSee;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.end,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 8,
    children: [
      TextButton(
        key: const ValueKey('speaker_offer_later'),
        onPressed: onLater,
        child: Text(t('later')),
      ),
      FilledButton.tonal(
        key: const ValueKey('speaker_offer_see'),
        onPressed: onSee,
        child: Text(t('plan_see')),
      ),
    ],
  );
}
