import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import '../l10n.dart';
import '../services/mic_devices.dart';
import '../settings.dart';

/// Keeps [mics] up to date while shown, so a microphone plugged in now
/// appears by itself.
mixin _WatchesMics<T extends StatefulWidget> on State<T> {
  final _lister = MicLister();
  Timer? _timer;
  bool _busy = false;
  List<InputDevice> mics = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_busy) return;
    _busy = true;
    final now = await _lister.list();
    _busy = false;
    if (!mounted) return;
    String ids(List<InputDevice> l) =>
        l.map((d) => '${d.id}|${d.label}').join('\n');
    if (ids(now) != ids(mics)) setState(() => mics = now);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lister.dispose();
    super.dispose();
  }
}

/// Asks which microphone to record from and keeps the answer for the next
/// recordings. Returns whether something was picked.
Future<bool> pickMicDevice(BuildContext context) async {
  final v = await showDialog<String>(
    context: context,
    builder: (_) => const _MicDialog(),
  );
  if (v == null) return false;
  await Settings.instance.set('micDevice', v);
  return true;
}

class _MicDialog extends StatefulWidget {
  const _MicDialog();

  @override
  State<_MicDialog> createState() => _MicDialogState();
}

class _MicDialogState extends State<_MicDialog> with _WatchesMics {
  @override
  Widget build(BuildContext context) {
    final choice = Settings.instance.micDevice;
    return SimpleDialog(
      title: Text(t('mic_dev')),
      children: [
        for (final e in micOptions(mics, choice).entries)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, e.key),
            child: Row(
              children: [
                Icon(
                  e.key == choice
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(e.value)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: Text(
            t('mic_dev_tips'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// The microphone the next recording uses; a tap changes it. Unless
/// [always], it only shows when there is something to say: another
/// microphone is connected or was chosen.
class MicTile extends StatefulWidget {
  const MicTile({super.key, this.always = false});

  final bool always;

  @override
  State<MicTile> createState() => _MicTileState();
}

class _MicTileState extends State<MicTile> with _WatchesMics {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Settings.instance,
    builder: (context, _) {
      final choice = Settings.instance.micDevice;
      final mic = chooseMic(mics, choice: choice);
      if (!widget.always && mic == null && choice.isEmpty) {
        return const SizedBox.shrink();
      }
      return ListTile(
        key: const ValueKey('mic_tile'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(mic == null ? Icons.mic_none : Icons.mic_external_on),
        title: Text(t('mic_dev')),
        subtitle: Text(
          mic == null && choice.isEmpty
              ? micOptions(mics, choice)['']!
              : micName(mic),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => pickMicDevice(context),
      );
    },
  );
}
