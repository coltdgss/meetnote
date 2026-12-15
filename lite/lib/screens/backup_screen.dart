import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../drive_backup.dart';
import '../i18n.dart';
import '../models.dart';
import '../settings.dart';

/// Turn backup to the user's own Google Drive on or off, and see how it went.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

/// One line on how backup stands, for the settings list and this screen.
String backupSummary(BackupProgress p) {
  if (!Settings.backupOn) return t('backup.sub_off');
  switch (p.status) {
    case BackupStatus.running:
      return t('backup.st_running', {'done': p.done, 'total': p.total});
    case BackupStatus.waitingWifi:
      return t('backup.st_wifi');
    case BackupStatus.needsSignIn:
      return t('backup.st_signin');
    case BackupStatus.full:
      return t('backup.st_full');
    case BackupStatus.failed:
      return t('backup.st_failed');
    case BackupStatus.done:
    case BackupStatus.idle:
    case BackupStatus.off:
      final last = DateTime.tryParse(Settings.backupLast);
      final line = last == null ? t('backup.st_never') : t('backup.st_done', {'time': dateLabel(last.toLocal())});
      return p.restored > 0 ? '$line · ${t('backup.st_restored', {'n': p.restored})}' : line;
  }
}

class _BackupScreenState extends State<BackupScreen> {
  bool _connecting = false;

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _connect() async {
    setState(() => _connecting = true);
    try {
      final token = await DriveAuth.token(ask: true);
      if (token == null) {
        _snack(t('backup.cancelled'));
        return;
      }
      await Settings.setBackupAccount('');
      await Settings.setBackupOn(true);
      if (mounted) setState(() {});
      // The first time also brings back meetings from an earlier phone.
      await Backup.i.run(restore: true, force: true);
    } on GoogleSignInException catch (e) {
      _snack(e.code == GoogleSignInExceptionCode.canceled ? t('backup.cancelled') : t('backup.not_ready'));
    } catch (_) {
      _snack(t('backup.not_ready'));
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('backup.disconnect_q')),
        content: Text(t('backup.disconnect_body')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('backup.disconnect'))),
        ],
      ),
    );
    if (ok != true) return;
    await Settings.setBackupOn(false);
    await Settings.setBackupAccount('');
    await Settings.setBackupLast('');
    await Backup.i.reset();
    await DriveAuth.disconnect();
    if (mounted) setState(() {});
  }

  Future<void> _now({bool restore = false}) async {
    final s = await Backup.i.run(restore: restore, force: true);
    if (s == BackupStatus.needsSignIn) await _connect();
  }

  @override
  Widget build(BuildContext context) {
    final on = Settings.backupOn;
    return Scaffold(
      appBar: AppBar(title: Text(t('backup.title'))),
      body: ValueListenableBuilder<BackupProgress>(
        valueListenable: Backup.i.progress,
        builder: (context, p, _) {
          final busy = p.status == BackupStatus.running || _connecting;
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(t('backup.intro')),
              ),
              if (!on)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    key: const Key('backup_connect'),
                    onPressed: busy ? null : _connect,
                    icon: const Icon(Icons.add_to_drive),
                    label: Text(t('backup.connect')),
                  ),
                )
              else ...[
                ListTile(
                  leading: const Icon(Icons.account_circle_outlined),
                  title: Text(t('backup.account')),
                  subtitle: Text(Settings.backupAccount.isEmpty ? '…' : Settings.backupAccount),
                ),
                ListTile(
                  leading: busy
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(p.status == BackupStatus.done || p.status == BackupStatus.idle
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined),
                  title: Text(backupSummary(p)),
                  subtitle: Text(t('backup.while_open')),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.graphic_eq),
                  title: Text(t('backup.audio')),
                  subtitle: Text(t('backup.audio_sub')),
                  value: Settings.backupAudio,
                  onChanged: (v) async {
                    await Settings.setBackupAudio(v);
                    setState(() {});
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.wifi),
                  title: Text(t('backup.wifi')),
                  subtitle: Text(t('backup.wifi_sub')),
                  value: Settings.backupWifiOnly,
                  onChanged: (v) async {
                    await Settings.setBackupWifiOnly(v);
                    setState(() {});
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: Text(t('backup.now')),
                  enabled: !busy,
                  onTap: _now,
                ),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: Text(t('backup.restore')),
                  subtitle: Text(t('backup.restore_sub')),
                  enabled: !busy,
                  onTap: () => _now(restore: true),
                ),
                ListTile(
                  leading: const Icon(Icons.link_off),
                  title: Text(t('backup.disconnect')),
                  enabled: !busy,
                  onTap: _disconnect,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
