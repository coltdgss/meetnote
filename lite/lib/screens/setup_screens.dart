import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import '../i18n.dart';
import '../langs.dart';
import '../models.dart';
import '../legal.dart';
import '../native.dart';
import '../packs.dart';
import '../settings.dart';
import '../setup.dart';
import '../transcriber.dart';
import 'packs_screen.dart';

/// Picks the display language, with a search box. Used on first start and
/// from Settings. Languages other than Vietnamese, Japanese and English are
/// marked as machine translated.
class LanguagePicker extends StatefulWidget {
  const LanguagePicker({super.key, required this.onPicked});
  final ValueChanged<String> onPicked;

  @override
  State<LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<LanguagePicker> {
  String _q = '';

  bool _match(UiLang l) {
    final q = _q.trim().toLowerCase();
    return q.isEmpty ||
        l.name.toLowerCase().contains(q) ||
        l.english.toLowerCase().contains(q) ||
        l.code == q;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: I18n.current,
      builder: (context, current, _) {
        final chosen = Settings.uiLanguage;
        Widget tile(String code, String title, String? sub) => ListTile(
          title: Text(title),
          subtitle: sub == null ? null : Text(sub),
          trailing: chosen == code ? const Icon(Icons.check) : null,
          onTap: () => widget.onPicked(code),
        );
        final device = uiLangOf(I18n.deviceLanguage()).name;
        final shown = uiLanguages.where(_match).toList();
        return Column(
          children: [
            if (uiLangOf(current).machineTranslated)
              ListTile(
                leading: const Icon(Icons.translate),
                title: Text(t('lang.machine_note')),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: t('lang.search'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            if (_q.trim().isEmpty) ...[
              tile('', t('lang.follow_device'), device),
              const Divider(height: 1),
            ],
            for (final l in shown)
              tile(
                l.code,
                l.name,
                l.machineTranslated
                    ? '${l.english} · ${t('lang.machine')}'
                    : l.english,
              ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(t('lang.none_found')),
              ),
          ],
        );
      },
    );
  }
}

Future<void> setUiLanguage(String code) async {
  await Settings.setUiLanguage(code);
  await I18n.load(code);
}

/// First start: choose the display language, then go on.
class FirstLanguageScreen extends StatelessWidget {
  const FirstLanguageScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                t('lang.pick_title'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            const SizedBox(height: 12),
            LanguagePicker(onPicked: setUiLanguage),
            Padding(
              padding: const EdgeInsets.all(24),
              child: FilledButton(
                onPressed: onDone,
                child: Text(t('common.next')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lists what to allow and install for the best transcripts, with one button
/// for each missing step. Nothing is changed without the user pressing it.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.firstRun = false, this.onDone});
  final bool firstRun;
  final VoidCallback? onDone;
  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with WidgetsBindingObserver {
  SetupStatus? _s;
  late List<String> _mine = SetupStatus.myLanguages();
  bool _pickLangs = false;
  String _langQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's settings: look again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final s = await SetupStatus.check();
    if (mounted) setState(() => _s = s);
  }

  Future<void> _mic() async {
    final rec = AudioRecorder();
    try {
      await rec.hasPermission();
    } finally {
      await rec.dispose();
    }
    await _check();
  }

  Future<void> _notif() async {
    await FlutterForegroundTask.requestNotificationPermission();
    await _check();
  }

  Future<void> _battery() async {
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    await _check();
  }

  Future<void> _openPacks() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PacksScreen()),
    );
    await _check();
  }

  Future<void> _download(Lang l) async {
    final ok = await Native.osDownload(l.locale);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? t('setup.lang_requested', {'lang': l.name})
              : t('setup.lang_request_failed'),
        ),
      ),
    );
    await _check();
  }

  Future<void> _done() async {
    await Settings.setSetupSeen(true);
    if (widget.onDone != null) {
      widget.onDone!();
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  Widget _step({
    required bool ok,
    required IconData icon,
    required String title,
    required String why,
    String? action,
    VoidCallback? onAction,
    bool optional = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle : icon,
              color: ok ? Colors.green : (optional ? cs.outline : cs.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    optional ? '$title · ${t('setup.optional')}' : title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(why, style: Theme.of(context).textTheme.bodySmall),
                  if (!ok && action != null) ...[
                    const SizedBox(height: 6),
                    FilledButton.tonal(
                      onPressed: onAction,
                      child: Text(action),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _langRow(String code, LangReady r) {
    final l = langOf(code);
    final p = suggestPack(code);
    final (String status, String? action, VoidCallback? onAction) = switch (r) {
      LangReady.phone => (t('setup.lang_phone'), null, null),
      LangReady.phoneDownloading => (t('setup.lang_downloading'), null, null),
      LangReady.phoneCanDownload => (
        t('setup.lang_can_download'),
        t('setup.lang_ask_phone'),
        () => _download(l),
      ),
      LangReady.pack => (
        t('setup.lang_pack', {'pack': p?.title ?? ''}),
        null,
        null,
      ),
      LangReady.packNeeded => (
        t('setup.lang_pack_needed', {
          'pack': p?.title ?? '',
          'size': sizeLabel(p?.bytes ?? 0),
        }),
        t('setup.get_pack'),
        _openPacks,
      ),
      LangReady.none => (t('setup.lang_none'), null, null),
    };
    final ok =
        r == LangReady.phone ||
        r == LangReady.pack ||
        r == LangReady.phoneDownloading;
    return ListTile(
      dense: true,
      leading: Icon(
        ok ? Icons.check : Icons.download_outlined,
        color: ok ? Colors.green : null,
      ),
      title: Text(l.name),
      subtitle: Text(status),
      trailing: action == null
          ? null
          : TextButton(onPressed: onAction, child: Text(action)),
    );
  }

  Widget _languages(SetupStatus s) {
    final ok = s.langStatus.values.every(
      (r) =>
          r == LangReady.phone ||
          r == LangReady.pack ||
          r == LangReady.phoneDownloading,
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: Icon(
                ok ? Icons.check_circle : Icons.translate,
                color: ok
                    ? Colors.green
                    : Theme.of(context).colorScheme.primary,
              ),
              title: Text(t('setup.langs_title')),
              subtitle: Text(t('setup.langs_why')),
              trailing: TextButton(
                onPressed: () => setState(() => _pickLangs = !_pickLangs),
                child: Text(
                  _pickLangs ? t('common.done') : t('setup.langs_change'),
                ),
              ),
            ),
            if (_pickLangs)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: t('lang.search'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _langQuery = v),
                ),
              ),
            if (_pickLangs)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final l in langs)
                      if (_mine.contains(l.code) || l.matches(_langQuery))
                        FilterChip(
                          label: Text(l.name),
                          selected: _mine.contains(l.code),
                          onSelected: (v) async {
                            final next = [..._mine];
                            v ? next.add(l.code) : next.remove(l.code);
                            if (next.isEmpty) return;
                            setState(() => _mine = next);
                            await Settings.setMyLanguages(next);
                            await _check();
                          },
                        ),
                  ],
                ),
              )
            else
              for (final e in s.langStatus.entries) _langRow(e.key, e.value),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.firstRun,
        title: Text(t('setup.title')),
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _check,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      s.missing == 0
                          ? t('setup.all_done')
                          : t('setup.intro', {'n': s.missing}),
                    ),
                  ),
                  _step(
                    ok: s.mic,
                    icon: Icons.mic_none,
                    title: t('setup.mic_title'),
                    why: t('setup.mic_why'),
                    action: t('setup.allow'),
                    onAction: _mic,
                  ),
                  _step(
                    ok: s.notifications,
                    icon: Icons.notifications_none,
                    title: t('setup.notif_title'),
                    why: t('setup.notif_why'),
                    action: t('setup.allow'),
                    onAction: _notif,
                  ),
                  _step(
                    ok: s.battery,
                    icon: Icons.battery_alert_outlined,
                    title: t('setup.battery_title'),
                    why: t('setup.battery_why'),
                    action: t('setup.battery_action'),
                    onAction: _battery,
                  ),
                  _languages(s),
                  _step(
                    ok: s.speakerPack,
                    icon: Icons.people_outline,
                    title: t('setup.speaker_title'),
                    why: t('setup.speaker_why', {
                      'size': sizeLabel(packSpeaker.bytes),
                    }),
                    action: t('setup.get_pack'),
                    onAction: _openPacks,
                    optional: true,
                  ),
                  _step(
                    ok: true,
                    icon: Icons.lock_outline,
                    title: t('setup.privacy_title'),
                    why: noticeOnDevice,
                  ),
                  if (!s.os.available)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        t('setup.no_os_engine'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: FilledButton(
                      onPressed: _done,
                      child: Text(
                        s.missing == 0 ? t('setup.start') : t('setup.later'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
