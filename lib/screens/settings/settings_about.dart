part of '../settings_screen.dart';

/// Shows whether Android may stop the app in the background, with a fix.
class _BatteryTile extends StatefulWidget {
  const _BatteryTile();

  @override
  State<_BatteryTile> createState() => _BatteryTileState();
}

class _BatteryTileState extends State<_BatteryTile>
    with WidgetsBindingObserver {
  bool? _ok;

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

  // Re-check when the user comes back from the system settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final ok = await BatteryHelper.isUnrestricted();
    if (mounted) setState(() => _ok = ok);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ok = _ok ?? true;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        ok ? Icons.battery_full : Icons.battery_alert,
        color: ok ? scheme.primary : scheme.error,
      ),
      title: Text(t('battery_title')),
      subtitle: Text(ok ? t('battery_ok') : t('battery_limited')),
      onTap: () async {
        await showBatteryGuide(context);
        _check();
      },
    );
  }
}

/// Logo, name, what the app does, and the ©coltdgss mark.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const BrandMark(size: 56),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Brand.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(t('about_text'), style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Text(
                    '${Brand.watermark} · ${DateTime.now().year}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(Brand.credit, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Text(
                    '${t('version')} ${versionLabel()}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const InstallCode(),
                  const SizedBox(height: 8),
                  Text(t('no_scraping'), style: theme.textTheme.bodySmall),
                  const _UpdateButton(),
                  TextButton.icon(
                    key: const ValueKey('licenses'),
                    onPressed: () {
                      addModelCredits();
                      showLicensePage(
                        context: context,
                        applicationName: Brand.name,
                        applicationVersion: versionLabel(),
                      );
                    },
                    icon: const Icon(Icons.copyright),
                    label: Text(
                      MaterialLocalizations.of(context).viewLicensesButtonLabel,
                    ),
                  ),
                  const _BugReportButton(),
                  if (isPlayEdition) const IdeaButton(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gathers a bug report (no keys, audio or meeting text), saves it where
/// the user can find it and opens the share sheet, so it can be sent to
/// whoever helps with the app. Nothing is sent anywhere by itself.
class _BugReportButton extends StatefulWidget {
  const _BugReportButton();

  @override
  State<_BugReportButton> createState() => _BugReportButtonState();
}

class _BugReportButtonState extends State<_BugReportButton> {
  bool _busy = false;

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final text = await buildBugReport();
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 16)
          .replaceAll(RegExp(r'[:T]'), '-');
      final name = 'meetnote-bug-report-$stamp.txt';
      final saved = await saveBugReport(name, text);
      if (saved != null) {
        messenger.showSnackBar(
          SnackBar(content: Text(t('bug_saved').replaceAll('{path}', saved))),
        );
      }
      final tmp = File(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$name',
      );
      await tmp.writeAsString(text, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tmp.path)],
          subject: '${Brand.name} bug report',
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(sayError(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        onPressed: _busy ? null : _send,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.bug_report_outlined),
        label: Text(t('bug_report')),
      ),
      Text(t('bug_report_desc'), style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

/// Looks for a newer app and offers the place to get it: Google Play for the
/// commercial edition, the GitHub release for the personal one.
class _UpdateButton extends StatefulWidget {
  const _UpdateButton();

  @override
  State<_UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<_UpdateButton> {
  bool _checking = false;

  Future<void> _check() async {
    final messenger = ScaffoldMessenger.of(context);
    if (isPlayEdition) {
      setState(() => _checking = true);
      final s = await PlayUpdate.check();
      if (!mounted) return;
      setState(() => _checking = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(playUpdateSnackBar(s));
      return;
    }
    if (appBuild <= 0) {
      messenger.showSnackBar(SnackBar(content: Text(t('update_manual'))));
      return;
    }
    setState(() => _checking = true);
    final u = await UpdateCheck.instance.check();
    if (!mounted) return;
    setState(() => _checking = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        u == null
            ? SnackBar(content: Text(t('update_latest')))
            : updateSnackBar(u),
      );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: _checking ? null : _check,
      icon: _checking
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.system_update_outlined, size: 18),
      label: Text(t('update_check')),
    ),
  );
}

/// Google Play's answer; a newer version comes with a button that opens it.
SnackBar playUpdateSnackBar(PlayUpdateState s) => SnackBar(
  content: Text(
    t(switch (s) {
      PlayUpdateState.available => 'play_update_available',
      PlayUpdateState.latest => 'update_latest',
      PlayUpdateState.elsewhere => 'play_update_elsewhere',
      PlayUpdateState.failed => 'play_update_failed',
    }),
  ),
  duration: const Duration(seconds: 12),
  persist: false,
  action: s == PlayUpdateState.available
      ? SnackBarAction(
          label: t('play_update_open'),
          onPressed: () =>
              launchUrl(PlayUpdate.page, mode: LaunchMode.externalApplication),
        )
      : null,
);

/// "A new MeetNote is out" with a button that opens its download page.
SnackBar updateSnackBar(AppUpdate u) => SnackBar(
  content: Text(t('update_available').replaceAll('{n}', '${u.build}')),
  duration: const Duration(seconds: 12),
  action: SnackBarAction(
    label: t('update_download'),
    onPressed: () =>
        launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication),
  ),
);
