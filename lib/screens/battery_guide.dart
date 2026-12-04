import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/recorder.dart';
import '../settings.dart';

/// Shown once before the first recording if Android may put the app to sleep.
Future<void> maybeShowBatteryGuide(BuildContext context) async {
  final s = Settings.instance;
  if (s.batteryGuideShown) return;
  if (await BatteryHelper.isUnrestricted()) {
    await s.setBool('batteryGuideShown', true);
    return;
  }
  if (!context.mounted) return;
  await showBatteryGuide(context);
  await s.setBool('batteryGuideShown', true);
}

Future<void> showBatteryGuide(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    icon: const Icon(Icons.battery_alert),
    title: Text(t('battery_title')),
    content: SingleChildScrollView(child: Text(t('battery_body'))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(t('later'))),
      FilledButton(
        onPressed: () async {
          await BatteryHelper.requestUnrestricted();
          if (c.mounted) Navigator.pop(c);
        },
        child: Text(t('allow')),
      ),
    ],
  ),
);
