import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../live_text.dart';
import '../i18n.dart';
import '../langs.dart';
import '../legal.dart';
import '../native.dart';
import '../packs.dart';
import '../audio_setup.dart';
import '../settings.dart';
import '../widgets/md.dart';
import 'legal_screens.dart';
import 'packs_screen.dart';
import 'setup_screens.dart';
import 'words_screen.dart';
import 'stats_screen.dart';
import '../stats.dart';
import 'storage_screen.dart';
import 'backup_screen.dart';
import '../drive_backup.dart';
import '../ads/ad_ids.dart';
import '../ads/ads.dart';
import '../ads/remove_ads.dart';
import 'templates_screen.dart';

const appVersion = '1.0.0';

/// All settings, in sections that match how people look for them.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() {});
  }

  /// Opens the user's mail app with an empty message to us; copies the
  /// address instead when there is no mail app.
  Future<void> _contact() async {
    final ok = await Native.emailReport(supportEmail, 'MeetNote Lite', '');
    if (ok || !mounted) return;
    await Clipboard.setData(const ClipboardData(text: supportEmail));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('settings.contact_copied', {'email': supportEmail}))),
      );
    }
  }

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          text,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary),
        ),
      );

  String _uiLangName() {
    final c = Settings.uiLanguage;
    if (c.isEmpty) return t('lang.follow_device');
    return uiLanguages.firstWhere((l) => l.code == c, orElse: () => uiLanguages.last).name;
  }

  Future<void> _pickUiLanguage() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: LanguagePicker(
            onPicked: (code) async {
              await setUiLanguage(code);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickMeetingLanguage() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final l in langs)
              ListTile(
                title: Text(l.name),
                trailing: Settings.meetingLanguage == l.code
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, l.code),
              ),
          ],
        ),
      ),
    );
    if (v != null) {
      await Settings.setMeetingLanguage(v);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final meeting = Settings.meetingLanguage.isEmpty ? 'vi' : Settings.meetingLanguage;
    final mine = Settings.myLanguages.map((c) => langOf(c).name).join(', ');
    return Scaffold(
      appBar: AppBar(title: Text(t('settings.title'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _header(t('settings.sec_app_language')),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(t('settings.app_language')),
            subtitle: Text(_uiLangName()),
            onTap: _pickUiLanguage,
          ),

          _header(t('settings.sec_transcribe')),
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: Text(t('settings.meeting_language')),
            subtitle: Text(langOf(meeting).name),
            onTap: _pickMeetingLanguage,
          ),
          ListTile(
            leading: const Icon(Icons.checklist),
            title: Text(t('settings.my_languages')),
            subtitle: Text(mine.isEmpty ? t('settings.my_languages_none') : mine),
            onTap: () => _open(const SetupScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.spellcheck),
            title: Text(t('settings.words')),
            subtitle: Text(t('settings.words_sub')),
            onTap: () => _open(const WordsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(t('settings.packs')),
            subtitle: Text(t('settings.packs_sub')),
            onTap: () => _open(const PacksScreen()),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.people_outline),
            title: Text(t('settings.split_speakers')),
            subtitle: Text(Packs.installed(packSpeaker)
                ? t('settings.split_speakers_sub')
                : t('settings.split_speakers_need_pack')),
            value: Settings.splitSpeakers,
            onChanged: (v) async {
              await Settings.setSplitSpeakers(v);
              setState(() {});
            },
          ),

          _header(t('settings.sec_record')),
          SwitchListTile(
            secondary: const Icon(Icons.campaign_outlined),
            title: Text(t('settings.consent_reminder')),
            subtitle: Text(t('settings.consent_reminder_sub')),
            value: Settings.consentReminder,
            onChanged: (v) async {
              await Settings.setConsentReminder(v);
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.spatial_audio_off_outlined),
            title: Text(t('mic.mode_title')),
            subtitle: Text(
              '${Settings.micMode == 'far' ? t('mic.far') : t('mic.near')}\n${deviceLine(DeviceAudio.current)}',
            ),
            isThreeLine: true,
            onTap: () async {
              final v = await showDialog<String>(
                context: context,
                builder: (c) => SimpleDialog(
                  title: Text(t('mic.mode_title')),
                  children: [
                    for (final mode in MicMode.values)
                      ListTile(
                        leading: Icon(
                          Settings.micMode == mode.name
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        title: Text(t('mic.${mode.name}')),
                        subtitle: Text(t('mic.${mode.name}_hint')),
                        onTap: () => Navigator.pop(c, mode.name),
                      ),
                  ],
                ),
              );
              if (v != null) {
                await Settings.setMicMode(v);
                setState(() {});
              }
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.graphic_eq),
            title: Text(t('mic.clean')),
            subtitle: Text(t('mic.clean_hint')),
            value: Settings.cleanAudio,
            onChanged: (v) async {
              await Settings.setCleanAudio(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.subtitles_outlined),
            title: Text(t('live.setting')),
            subtitle: Text(
              DeviceAudio.current.tier == DeviceTier.low
                  ? t('live.setting_sub_weak')
                  : t('live.setting_sub'),
            ),
            value: LiveCaptions.enabled,
            onChanged: (v) async {
              await Settings.setLiveText(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.headset_mic_outlined),
            title: Text(t('settings.external_mic')),
            subtitle: Text(t('settings.external_mic_sub')),
            value: Settings.preferExternalMic,
            onChanged: (v) async {
              await Settings.setPreferExternalMic(v);
              setState(() {});
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.tips_and_updates_outlined),
            title: Text(t('settings.record_tips')),
            subtitle: Text(t('settings.record_tips_sub')),
            value: Settings.recordTips,
            onChanged: (v) async {
              await Settings.setRecordTips(v);
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: Text(t('settings.permissions')),
            subtitle: Text(t('settings.permissions_sub')),
            onTap: () => _open(const SetupScreen()),
          ),

          _header(t('settings.sec_storage')),
          ListTile(
            leading: const Icon(Icons.storage),
            title: Text(t('settings.storage')),
            subtitle: Text(t('settings.storage_sub')),
            onTap: () => _open(const StorageScreen()),
          ),
          ValueListenableBuilder<BackupProgress>(
            valueListenable: Backup.i.progress,
            builder: (context, p, _) => ListTile(
              key: const Key('settings_backup'),
              leading: const Icon(Icons.add_to_drive),
              title: Text(t('backup.title')),
              subtitle: Text(backupSummary(p)),
              onTap: () => _open(const BackupScreen()),
            ),
          ),

          _header(t('settings.sec_share')),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: Text(t('settings.templates')),
            subtitle: Text(t('settings.templates_sub')),
            onTap: () => _open(const TemplatesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(t('settings.share_note')),
            subtitle: Text(noticeSendOut),
          ),

          if (AdIds.enabled) ...[
            _header(t('ads.section')),
            StreamBuilder<RemoveAdsState>(
              stream: RemoveAds.i.changes,
              initialData: RemoveAds.i.state,
              builder: (context, snap) {
                final st = Ads.adFree.value ? RemoveAdsState.bought : snap.data!;
                final price = RemoveAds.i.product?.price ?? '';
                return ListTile(
                  key: const Key('settings_remove_ads'),
                  leading: const Icon(Icons.block),
                  title: Text(t('ads.remove')),
                  subtitle: Text(switch (st) {
                    RemoveAdsState.bought => t('ads.removed'),
                    RemoveAdsState.ready => t('ads.remove_sub', {'price': price}),
                    RemoveAdsState.pending => t('ads.pending'),
                    RemoveAdsState.error => t('ads.error'),
                    RemoveAdsState.unavailable => t('ads.not_available'),
                  }),
                  onTap: st == RemoveAdsState.ready ? RemoveAds.i.buy : null,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: Text(t('ads.restore')),
              onTap: () async {
                await RemoveAds.i.restore();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('ads.restore_sent'))));
                }
              },
            ),
            ValueListenableBuilder<bool>(
              valueListenable: Ads.privacyOptions,
              builder: (context, show, _) => show
                  ? ListTile(
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: Text(t('ads.privacy_options')),
                      onTap: Ads.showPrivacyOptions,
                    )
                  : const SizedBox.shrink(),
            ),
          ],

          _header(t('settings.sec_privacy')),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(t('settings.on_device')),
            subtitle: Text(noticeOnDevice),
          ),
          ListTile(
            leading: const Icon(Icons.query_stats),
            title: Text(t('stats.title')),
            subtitle: Text(Stats.enabled ? t('stats.state_on') : t('stats.state_off')),
            onTap: () => _open(const StatsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: Text(t('settings.contact')),
            subtitle: Text(t('settings.contact_sub', {'email': supportEmail})),
            onTap: _contact,
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(t('legal.privacy')),
            onTap: () => openLegalDoc(context, 'privacy'),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: Text(t('legal.terms')),
            onTap: () => openLegalDoc(context, 'terms'),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(t('settings.licenses')),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'MeetNote Lite',
              applicationVersion: appVersion,
            ),
          ),

          _header(t('settings.sec_help')),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: Text(t('settings.guide')),
            onTap: () => _open(const GuideScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.rocket_launch_outlined),
            title: Text(t('settings.setup')),
            onTap: () => _open(const SetupScreen()),
          ),

          _header(t('settings.sec_about')),
          ListTile(
            leading: const Icon(Icons.apps),
            title: const Text('MeetNote Lite'),
            subtitle: Text(t('settings.version', {'v': appVersion})),
            onLongPress: () =>
                Clipboard.setData(const ClipboardData(text: 'MeetNote Lite $appVersion')),
          ),
        ],
      ),
    );
  }
}

/// Languages the guide is written in; others show the English guide with a
/// short note in the display language.
const guideLanguages = {'vi', 'en', 'ja'};

/// How to get the most out of the app, in the display language.
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final code = I18n.current.value;
    return MarkdownScreen(
      title: t('settings.guide'),
      load: () async {
        if (guideLanguages.contains(code)) {
          return rootBundle.loadString('assets/guide/$code.md');
        }
        final en = await rootBundle.loadString('assets/guide/en.md');
        return '**${t('guide.fallback')}**\n\n$en';
      },
    );
  }
}
