import 'package:material_ui/material_ui.dart';

import '../ads/ad_banner.dart';
import '../i18n.dart';
import '../langs.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';
import '../stats.dart';

/// Shows which languages the phone already transcribes by itself, and the
/// app's own packs for the rest. Nothing is downloaded without a tap.
class PacksScreen extends StatefulWidget {
  const PacksScreen({super.key});
  @override
  State<PacksScreen> createState() => _PacksScreenState();
}

class _PacksScreenState extends State<PacksScreen> {
  OsSpeech? _os;
  final Map<String, double> _progress = {};
  final Set<String> _cancel = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final os = await Native.osSpeech();
    if (mounted) setState(() => _os = os);
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _install(Pack p) async {
    final free = await Native.freeBytes(Packs.root());
    if (free >= 0 && free < p.bytes * 3) {
      _snack(t('packs.need_space', {'size': sizeLabel(p.bytes * 3)}));
      return;
    }
    setState(() => _progress[p.id] = 0);
    try {
      await Packs.install(
        p,
        onProgress: (v) {
          if (mounted) setState(() => _progress[p.id] = v);
        },
        cancelled: () => _cancel.contains(p.id),
      );
      _snack(t('packs.installed', {'pack': p.title}));
    } catch (e) {
      if (!isCancel(e)) {
        await Stats.error('pack', e);
        _snack(t('packs.install_failed', {'pack': p.title, 'e': e}));
      }
    } finally {
      _cancel.remove(p.id);
      if (mounted) setState(() => _progress.remove(p.id));
    }
  }

  Future<void> _remove(Pack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('packs.remove_title', {'pack': p.title})),
        content: Text(
          t('packs.remove_body', {'size': sizeLabel(Packs.sizeOnDisk(p))}),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('packs.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('packs.remove'))),
        ],
      ),
    );
    if (ok != true) return;
    await Packs.remove(p);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final os = _os;
    return Scaffold(
      // A small ad, never while recording (see lib/ads).
      bottomNavigationBar: const AdBanner(),
      appBar: AppBar(title: Text(t('packs.title'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _Header(t('packs.os_header')),
          if (os == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            )
          else if (!os.available)
            ListTile(
              title: Text(t('packs.os_unavailable')),
              subtitle: Text(t('packs.os_unavailable_hint')),
            )
          else ...[
            _osUpdateCard(),
            for (final l in langs) _osTile(os, l),
          ],
          _Header(t('packs.app_header')),
          for (final p in allPacks) _packTile(p),
        ],
      ),
    );
  }

  Widget _packTile(Pack p) {
    final busy = _progress[p.id];
    final installed = Packs.installed(p);
    final outdated = Packs.outdated(p);
    final at = Packs.installedAt(p);
    final version = p.version.isEmpty ? '' : ' · ${t('packs.version', {'v': p.version})}';
    return ListTile(
      title: Text(p.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.about}\n${sizeLabel(p.bytes)} · ${p.license}$version'),
          if (installed && at != null)
            Text(t('packs.installed_on', {'date': _date(at)})),
          if (outdated)
            Text(
              t('packs.update_available'),
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          if (busy != null) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: busy > 0 ? busy : null),
          ],
        ],
      ),
      isThreeLine: true,
      trailing: busy != null
          ? IconButton(
              tooltip: t('packs.cancel_download'),
              icon: const Icon(Icons.close),
              onPressed: () => _cancel.add(p.id),
            )
          : installed
              ? IconButton(
                  tooltip: t('packs.remove'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(p),
                )
              : outdated
                  ? TextButton(
                      onPressed: () => _install(p),
                      child: Text(t('packs.update')),
                    )
                  : IconButton(
                      tooltip: t('packs.download'),
                      icon: const Icon(Icons.download),
                      onPressed: () => _install(p),
                    ),
    );
  }

  static String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// The phone's own languages update with its speech service, not with
  /// this app: say so, and open the places where the user can update them.
  Widget _osUpdateCard() => Card(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('packs.os_update_hint')),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      if (!await Native.openSpeechServiceStore()) {
                        _snack(t('packs.os_open_failed'));
                      }
                    },
                    child: Text(t('packs.os_open_store')),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      if (!await Native.openVoiceSettings()) {
                        _snack(t('packs.os_open_failed'));
                      }
                    },
                    child: Text(t('packs.os_open_settings')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _osTile(OsSpeech os, Lang l) {
    final has = os.has(l.locale);
    final can = os.canDownload(l.locale);
    final pending = os.pending.any(
      (x) => x.toLowerCase().startsWith(l.locale.split('-').first.toLowerCase()),
    );
    return ListTile(
      dense: true,
      title: Text(l.name),
      subtitle: Text(
        has
            ? t('packs.os_has')
            : pending
                ? t('packs.os_pending')
                : can
                    ? t('packs.os_can')
                    : t('packs.os_unsupported'),
      ),
      trailing: !has && can && !pending
          ? TextButton(
              onPressed: () async {
                final ok = await Native.osDownload(l.locale);
                _snack(
                  ok
                      ? t('packs.os_requested', {'lang': l.name})
                      : t('packs.os_failed'),
                );
                await _load();
              },
              child: Text(t('packs.get')),
            )
          : has
              ? TextButton(
                  onPressed: () async {
                    final ok = await Native.osDownload(l.locale);
                    _snack(
                      ok
                          ? t('packs.os_check_requested', {'lang': l.name})
                          : t('packs.os_failed'),
                    );
                    await _load();
                  },
                  child: Text(t('packs.os_check')),
                )
              : null,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}
