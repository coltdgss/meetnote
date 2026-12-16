import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../main.dart' show messengerKey;
import '../services/local_speech.dart';
import '../settings.dart';
import 'widgets.dart';

/// Names of the meeting languages a pack covers, in the picker's words.
String packLanguages(LocalPack p) => [
  for (final c in p.languages)
    c == 'auto' ? t('lang_auto') : (languageOf(c)?.native ?? c),
].join(', ');

/// Downloads and removes the on-device language packs. Downloads go on in
/// the background: leaving the screen does not stop them, and a toast
/// says when one is ready.
class LanguagePacksScreen extends StatefulWidget {
  const LanguagePacksScreen({super.key});

  @override
  State<LanguagePacksScreen> createState() => _LanguagePacksScreenState();
}

class _LanguagePacksScreenState extends State<LanguagePacksScreen> {
  final _packs = LocalPacks.instance;

  @override
  void initState() {
    super.initState();
    _packs.refresh();
  }

  Future<void> _download(LocalPack p) async {
    await _packs.download(p);
    if (_packs.installed.contains(p.id)) {
      // App-wide: the user may have left this screen meanwhile.
      messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(t('pack_downloaded').replaceAll('{x}', p.name))),
      );
    }
  }

  Future<void> _delete(LocalPack p) async {
    final ok = await confirmAction(
      context,
      t('pack_delete_confirm').replaceAll('{x}', p.name),
      action: t('delete'),
      destructive: true,
    );
    if (ok) await _packs.delete(p);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = Settings.instance;
    return Scaffold(
      appBar: AppBar(title: Text(t('lang_packs'))),
      body: Readable(
        child: ListenableBuilder(
          listenable: Listenable.merge([_packs, s]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(t('lang_packs_desc'), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('live_local')),
                subtitle: Text(t('live_local_desc')),
                value: s.liveStt == 'local',
                onChanged: (v) => s.set('liveStt', v ? 'local' : 'off'),
              ),
              const SizedBox(height: 8),
              for (final p in localPacks) _card(p, theme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(LocalPack p, ThemeData theme) {
    final ready = _packs.installed.contains(p.id);
    final progress = _packs.downloading[p.id];
    final error = _packs.errors[p.id];
    final mb = (p.downloadBytes / 1e6).round();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ready ? Icons.offline_pin : Icons.download_for_offline,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(p.name, style: theme.textTheme.titleSmall),
                ),
                if (progress != null)
                  TextButton(
                    onPressed: () => _packs.cancel(p.id),
                    child: Text(t('cancel')),
                  )
                else if (ready)
                  IconButton(
                    tooltip: t('delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(p),
                  )
                else
                  FilledButton.tonal(
                    onPressed: () => _download(p),
                    child: Text(t('pack_download').replaceAll('{mb}', '$mb')),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              t('pack_langs').replaceAll('{x}', packLanguages(p)),
              style: theme.textTheme.bodySmall,
            ),
            if (ready)
              Text(
                t('pack_ready').replaceAll('{mb}', '${p.diskMb}'),
                style: theme.textTheme.bodySmall,
              ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: LinearProgressIndicator(
                  value: progress >= .97 ? null : progress,
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  t('pack_failed').replaceAll('{e}', friendlyError(error)),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
