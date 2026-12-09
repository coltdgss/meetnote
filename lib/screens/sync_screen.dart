import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n.dart';
import '../platform.dart';
import '../services/google_desktop_auth.dart';
import '../services/local_backup.dart';
import '../services/sync.dart';
import 'widgets.dart';

/// Google Drive backup: connect an account, choose where files go, sync now,
/// and see when the last sync ran.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  final _sync = SyncService.instance;
  String _mode = 'folder';
  bool _busy = false;

  /// Google answered that this app has no OAuth client yet.
  bool _notSetUp = false;

  /// Windows: a Google "Desktop app" OAuth client is known (built in or
  /// picked by the user).
  bool _hasClient = isAndroid;

  @override
  void initState() {
    super.initState();
    _sync.init().then((_) {
      if (mounted) setState(() => _mode = _sync.mode);
    });
    if (!isAndroid) {
      DesktopGoogleAuth.instance.hasClient.then((v) {
        if (mounted) setState(() => _hasClient = v);
      });
    }
  }

  /// Windows: reads the client JSON file downloaded from Google Cloud.
  Future<void> _pickClient() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    final text = await File(picked.first.path!).readAsString();
    final ok = await DesktopGoogleAuth.instance.saveClient(text);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('drive_client_bad'))));
      return;
    }
    setState(() {
      _hasClient = true;
      _notSetUp = false;
    });
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      await _sync.connect(_mode);
      // The first sync uploads this phone's data, or restores the backup
      // onto a new phone.
      _sync.sync();
    } on DriveSetupException catch (e) {
      if (e.problem == DriveSetupProblem.notSetUp && mounted) {
        setState(() => _notSetUp = true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${t('drive_connect_failed')}\n$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('drive_disconnect')),
        content: Text(t('drive_disconnect_desc')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('drive_disconnect')),
          ),
        ],
      ),
    );
    if (ok == true) await _sync.disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('drive_backup'))),
      body: Readable(
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: _sync,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(t('backup_intro'), style: theme.textTheme.bodyMedium),
                SectionTitle(t('local_backup'), icon: Icons.save_alt),
                const _LocalSection(),
                SectionTitle(t('drive_section'), icon: Icons.add_to_drive),
                ...[
                  Text(
                    t(isAndroid ? 'drive_intro' : 'drive_intro_desktop'),
                    style: theme.textTheme.bodySmall,
                  ),
                  SectionTitle(t('drive_account'), icon: Icons.account_circle),
                  if (_sync.connected) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.cloud_done_outlined),
                      title: Text(_sync.email),
                      subtitle: Text(
                        _sync.mode == 'hidden'
                            ? t('drive_mode_hidden')
                            : t('drive_mode_folder'),
                      ),
                      trailing: TextButton(
                        onPressed: _sync.running ? null : _disconnect,
                        child: Text(t('drive_disconnect')),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _sync.running ? null : _sync.sync,
                      icon: _sync.running
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: Text(
                        _sync.running
                            ? '${t('drive_syncing')} ${_sync.progress}'
                            : t('drive_sync_now'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_sync.lastSync != null)
                      Text(
                        '${t('drive_last_sync')}: ${fmtDate(_sync.lastSync!)}'
                        '${_sync.running ? '' : ' · ↑${_sync.uploaded} ↓${_sync.downloaded}'}',
                        style: theme.textTheme.bodySmall,
                      ),
                    if (_sync.lastError != null && !_sync.running)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _sync.lastError!.contains('drive_signin_needed')
                              ? t('drive_signin_needed')
                              : '${t('drive_error')}\n${_sync.lastError}',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    SectionTitle(t('drive_options'), icon: Icons.tune),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('drive_auto')),
                      subtitle: Text(t('drive_auto_desc')),
                      value: _sync.auto,
                      onChanged: _sync.setAuto,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('drive_wifi')),
                      value: _sync.wifiOnly,
                      onChanged: _sync.auto ? _sync.setWifiOnly : null,
                    ),
                  ] else if (!_hasClient || (_notSetUp && !isAndroid)) ...[
                    _DesktopClientCard(
                      notSetUp: _notSetUp,
                      onPick: _pickClient,
                    ),
                  ] else ...[
                    RadioGroup<String>(
                      groupValue: _mode,
                      onChanged: (v) => setState(() => _mode = v ?? _mode),
                      child: Column(
                        children: [
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: 'folder',
                            title: Text(t('drive_mode_folder')),
                            subtitle: Text(t('drive_mode_folder_desc')),
                          ),
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: 'hidden',
                            title: Text(t('drive_mode_hidden')),
                            subtitle: Text(t('drive_mode_hidden_desc')),
                          ),
                        ],
                      ),
                    ),
                    if (_notSetUp)
                      Card(
                        color: theme.colorScheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            t('drive_not_setup'),
                            style: TextStyle(
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _busy ? null : _connect,
                      icon: const Icon(Icons.login),
                      label: Text(t('drive_connect')),
                    ),
                  ],
                  SectionTitle(
                    t('drive_what'),
                    icon: Icons.inventory_2_outlined,
                  ),
                  Text(t('drive_what_desc'), style: theme.textTheme.bodySmall),
                ],
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Windows: how to make a Google "Desktop app" OAuth client, and a button
/// to pick the JSON file Google Cloud gives for it.
class _DesktopClientCard extends StatelessWidget {
  const _DesktopClientCard({required this.notSetUp, required this.onPick});
  final bool notSetUp;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notSetUp)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t('drive_client_rejected'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Text(t('drive_client_needed'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        SelectableText(
          t('drive_client_steps'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.file_open_outlined),
          label: Text(t('drive_client_pick')),
        ),
      ],
    );
  }
}

/// Backup to a file on the phone, and restore from one. Needs no account.
class _LocalSection extends StatefulWidget {
  const _LocalSection();

  @override
  State<_LocalSection> createState() => _LocalSectionState();
}

class _LocalSectionState extends State<_LocalSection> {
  final _b = LocalBackup.instance;

  @override
  void initState() {
    super.initState();
    _b.init();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Saves a backup to Download/MeetNote, or opens the share sheet when
  /// [share] is set or the folder cannot be written.
  Future<void> _backup({required bool share}) async {
    File zip;
    try {
      zip = await _b.create();
    } catch (e) {
      _snack('${t('backup_failed')}\n$e');
      return;
    }
    if (!share) {
      final path = await _b.saveToDownloads(zip);
      if (path != null) {
        _snack(t('backup_saved').replaceAll('{p}', path));
        return;
      }
    }
    await SharePlus.instance.share(
      ShareParams(files: [XFile(zip.path)], subject: t('local_backup')),
    );
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked.isEmpty || picked.first.path == null) return;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('restore_q')),
        content: Text(t('restore_desc')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('restore')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await _b.restore(File(picked.first.path!));
      _snack(
        t('restore_done')
            .replaceAll('{a}', '${r.added}')
            .replaceAll('{u}', '${r.updated + r.merged}')
            .replaceAll('{k}', '${r.kept}'),
      );
    } on FormatException {
      _snack(t('restore_not_backup'));
    } catch (e) {
      _snack('${t('restore_failed')}\n$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _b,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t('local_backup_desc'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _b.running ? null : () => _backup(share: false),
            icon: _b.running
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            label: Text(
              _b.running
                  ? '${t('backup_working')} ${_b.progress}'
                  : t('backup_to_downloads'),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _b.running ? null : () => _backup(share: true),
                  icon: const Icon(Icons.share),
                  label: Text(t('backup_share')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _b.running ? null : _restore,
                  icon: const Icon(Icons.restore),
                  label: Text(t('restore')),
                ),
              ),
            ],
          ),
          if (_b.lastTime != null && _b.lastPath != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${t('backup_last')}: ${fmtDate(_b.lastTime!)}\n${_b.lastPath}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t('backup_daily')),
            subtitle: Text(t('backup_daily_desc')),
            value: _b.daily,
            onChanged: _b.setDaily,
          ),
        ],
      ),
    );
  }
}
