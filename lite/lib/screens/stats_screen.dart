import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../i18n.dart';
import '../langs.dart';
import '../legal.dart' show supportEmail;
import '../native.dart';
import '../stats.dart';
import 'settings_screen.dart' show appVersion;

/// Quality statistics: the switch, what is counted, the counts themselves,
/// and a report the user reads in full before choosing to email it.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  void _snack(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _toggle(bool on) async {
    if (!on && Stats.counts.isNotEmpty) {
      final ok = await _confirm(t('stats.off_title'), t('stats.off_body'), t('stats.off_yes'));
      if (!ok) return;
    }
    await Stats.setEnabled(on);
    if (mounted) setState(() {});
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _clear() async {
    final ok = await _confirm(t('stats.clear_title'), t('stats.clear_body'), t('stats.clear_yes'));
    if (!ok) return;
    await Stats.clear();
    if (mounted) setState(() {});
    _snack(t('stats.cleared'));
  }

  /// The exact email the user would send: a short line, then the report.
  String _mailBody(String report) => '${t('stats.mail_intro')}\n\n$report';

  /// One tap, then a confirm that shows the recipient and the whole email.
  /// On confirm the user's own mail app opens with it filled in; the user
  /// presses Send there. The app itself sends nothing.
  Future<void> _send() async {
    final report = Stats.report(appVersion: appVersion);
    final body = _mailBody(report);
    final subject = t('stats.share_subject');
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('stats.confirm_title')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('stats.confirm_to', {'email': supportEmail}),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(t('stats.confirm_subject', {'subject': subject})),
                const SizedBox(height: 8),
                Text(t('stats.preview_hint')),
                const SizedBox(height: 12),
                SelectableText(
                  body,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('common.cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, 'share'), child: Text(t('stats.share_other'))),
          FilledButton(onPressed: () => Navigator.pop(c, 'mail'), child: Text(t('stats.confirm_yes'))),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'share') {
      await SharePlus.instance.share(ShareParams(text: body, subject: subject));
      return;
    }
    final opened = await Native.emailReport(supportEmail, subject, body);
    if (!mounted) return;
    if (opened) {
      _snack(t('stats.mail_opened'));
    } else {
      await Clipboard.setData(ClipboardData(
        text: '${t('stats.confirm_to', {'email': supportEmail})}\n'
            '${t('stats.confirm_subject', {'subject': subject})}\n\n$body',
      ));
      if (mounted) _snack(t('stats.no_mail', {'email': supportEmail}));
    }
  }

  String _label(String key) {
    final p = key.split('|');
    final what = t('stats.key_${p[0]}');
    final parts = [
      if (p.length > 1 && p[1].isNotEmpty) langOf(p[1]).name,
      if (p.length > 2 && p[2].isNotEmpty) t('stats.engine_${p[2]}'),
      if (p.length > 3 && p[3].isNotEmpty) p[3],
    ];
    return parts.isEmpty ? what : '$what · ${parts.join(' · ')}';
  }

  String _value(String key, int n) {
    if (key.startsWith('${StatKey.seconds.name}|')) {
      return t('stats.minutes', {'n': (n / 60).round()});
    }
    return '$n';
  }

  @override
  Widget build(BuildContext context) {
    final counts = Stats.counts;
    final keys = counts.keys.toList()..sort();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('stats.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t('stats.switch')),
            subtitle: Text(t('stats.switch_sub')),
            value: Stats.enabled,
            onChanged: _toggle,
          ),
          const SizedBox(height: 8),
          Text(t('stats.what_header'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(t('stats.what_counted')),
          const SizedBox(height: 8),
          Text(t('stats.what_not')),
          const SizedBox(height: 8),
          Text(t('stats.where')),
          const SizedBox(height: 20),
          Text(
            Stats.since.isEmpty
                ? t('stats.counts_header')
                : t('stats.counts_since', {'date': Stats.since}),
            style: theme.textTheme.titleSmall,
          ),
          if (keys.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(Stats.enabled ? t('stats.empty_on') : t('stats.empty_off')),
            )
          else
            for (final k in keys)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_label(k)),
                trailing: Text(_value(k, counts[k]!)),
              ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: keys.isEmpty ? null : _send,
            icon: const Icon(Icons.outgoing_mail),
            label: Text(t('stats.send')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: keys.isEmpty ? null : _clear,
            icon: const Icon(Icons.delete_outline),
            label: Text(t('stats.clear')),
          ),
        ],
      ),
    );
  }
}
