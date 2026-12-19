import '../services/bug_report.dart';

import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../platform.dart';
import '../services/key_check.dart';
import '../services/openrouter_auth.dart';
import '../services/learning.dart';
import '../services/calendar.dart';
import '../services/google_desktop_auth.dart';
import '../services/prompts.dart';
import '../services/recorder.dart';
import '../services/system_audio.dart';
import '../services/sync.dart';
import '../services/update_check.dart';
import '../services/usage.dart';
import '../settings.dart';
import '../version.dart';
import 'battery_guide.dart';
import 'dictionary_screen.dart';
import 'language_packs_screen.dart';
import 'people_screen.dart';
import 'sync_screen.dart';
import 'widgets.dart';
import '../languages.dart';

part 'settings/settings_about.dart';
part 'settings/settings_fields.dart';
part 'settings/settings_usage.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([s, Usage.instance, _Group.open]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(t('settings')),
          actions: [
            if (_Group.open.value.isEmpty)
              IconButton(
                tooltip: t('expand_all'),
                icon: const Icon(Icons.unfold_more),
                onPressed: () => _Group.open.value = {..._Group.all},
              )
            else
              IconButton(
                tooltip: t('collapse_all'),
                icon: const Icon(Icons.unfold_less),
                onPressed: () => _Group.open.value = {},
              ),
          ],
        ),
        body: Readable(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _Section(t('sec_general'), icon: Icons.tune),
                _Group(
                  id: 'language',
                  title: t('grp_language'),
                  icon: Icons.translate,
                  summary: [
                    t('sum_meeting').replaceAll(
                      '{l}',
                      languageOptions[s.meetingLang] ?? t('lang_auto'),
                    ),
                    t('sum_output').replaceAll(
                      '{l}',
                      languageOptions[s.outputLang] ??
                          t('lang_${s.outputLang}'),
                    ),
                  ].join(' · '),
                  children: [
                    _Choice(
                      label: t('ui_lang'),
                      value: s.uiLang,
                      options: {'system': t('lang_system'), ...languageOptions},
                      onChanged: (v) => s.set('uiLang', v),
                    ),
                    _Choice(
                      label: t('meeting_lang'),
                      value: s.meetingLang,
                      options: {'auto': t('lang_auto'), ...languageOptions},
                      onChanged: (v) => s.set('meetingLang', v),
                    ),
                    _Choice(
                      // A swap changes both: shown again with the new value.
                      key: ValueKey('quickLangA-${s.quickLangA}'),
                      label: t('quick_lang_a'),
                      value: s.quickLangA,
                      options: languageOptions,
                      onChanged: (v) => _setQuickLangs(v, s.quickLangB),
                    ),
                    _Choice(
                      // A swap changes both: shown again with the new value.
                      key: ValueKey('quickLangB-${s.quickLangB}'),
                      label: t('quick_lang_b'),
                      value: s.quickLangB,
                      options: languageOptions,
                      onChanged: (v) => _setQuickLangs(s.quickLangA, v),
                      help: t('quick_lang_help'),
                    ),
                    _Choice(
                      label: t('output_lang'),
                      value: s.outputLang,
                      options: {
                        ...languageOptions,
                        'meeting': t('lang_meeting'),
                        'both': t('lang_both'),
                      },
                      onChanged: (v) => s.set('outputLang', v),
                    ),
                  ],
                ),
                _Section(t('sec_ai'), icon: Icons.auto_awesome),
                _Group(
                  id: 'ai',
                  title: t('grp_ai'),
                  icon: Icons.auto_awesome_outlined,
                  summary: [
                    t('plan_${s.plan}_short'),
                    {
                      providerLabel(s.effectiveStt),
                      providerLabel(s.effectiveLlm),
                    }.join(' + '),
                  ].join(' · '),
                  children: [
                    _Choice(
                      label: t('plan'),
                      value: s.plan,
                      options: {'free': t('plan_free'), 'paid': t('plan_paid')},
                      onChanged: (v) => s.set('plan', v),
                      help: t('plan_${s.plan}_desc'),
                    ),
                    if (!s.isFree) ...[
                      const _Presets(),
                      _Choice(
                        label: t('stt_provider'),
                        value: s.sttProvider,
                        options: const {
                          'assemblyai': 'AssemblyAI',
                          'gemini': 'Google Gemini',
                        },
                        onChanged: (v) => s.set('sttProvider', v),
                        help: s.sttProvider == 'gemini'
                            ? t('stt_gemini_note')
                            : t('stt_assemblyai_note'),
                      ),
                      _Choice(
                        label: t('llm_provider'),
                        value: s.llmProvider,
                        options: const {
                          'claude': 'Anthropic Claude',
                          'gemini': 'Google Gemini',
                          'openai': 'OpenAI',
                          'openrouter': 'OpenRouter (Claude, Gemini, GPT)',
                        },
                        onChanged: (v) => s.set('llmProvider', v),
                      ),
                      if (!s.isFree) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.swap_horiz),
                          title: Text(t('llm_auto_switch')),
                          subtitle: Text(t('llm_auto_switch_desc')),
                          value: s.llmAutoSwitch,
                          onChanged: (v) => s.setBool('llmAutoSwitch', v),
                        ),
                        if (s.llmChain.length > 1)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              t('llm_order_note').replaceAll(
                                '{list}',
                                s.llmChain.map(providerLabel).join(' → '),
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                      ],
                      for (final (chosen, used) in [
                        (s.sttProvider, s.effectiveStt),
                        (s.llmProvider, s.effectiveLlm),
                      ])
                        if (chosen != used)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              t('plan_auto_note')
                                  .replaceAll('{p}', providerLabel(used)),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                    ],
                    const Divider(height: 24),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        t('sub_live'),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    _Choice(
                      label: t('live_stt'),
                      value:
                          s.isFree && s.liveStt != 'off' && s.liveStt != 'local'
                          ? 'gemini'
                          : s.liveStt,
                      options: {
                        'off': t('live_off'),
                        'local': t('live_local'),
                        'gemini': 'Google Gemini',
                        if (!s.isFree) ...{
                          'assemblyai': 'AssemblyAI',
                          'soniox': 'Soniox',
                        },
                      },
                      onChanged: (v) => s.set('liveStt', v),
                      help: s.liveStt == 'off'
                          ? t('live_off_desc')
                          : [
                              t(
                                'live_${s.isFree && s.liveStt != 'local' ? 'gemini' : s.liveStt}_desc',
                              ),
                              if (s.effectiveLive == null)
                                t('live_no_key').replaceAll(
                                  '{p}',
                                  providerLabel(
                                    s.isFree ? 'gemini' : s.liveStt,
                                  ),
                                ),
                            ].join('\n'),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.download_for_offline_outlined),
                      title: Text(t('lang_packs')),
                      subtitle: Text(t('lang_packs_short')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const LanguagePacksScreen(),
                        ),
                      ),
                    ),
                    if (!s.isFree)
                      _Choice(
                        label: t('analyse_when'),
                        value: s.liveNotes ? 'live' : 'after',
                        options: {
                          'live': t('analyse_live'),
                          'after': t('analyse_after'),
                        },
                        onChanged: (v) => s.setBool('liveNotes', v == 'live'),
                        help: [
                          t(
                            s.liveNotes
                                ? 'live_notes_desc'
                                : 'analyse_after_desc',
                          ),
                          if (s.liveNotes && s.liveStt == 'off')
                            t('analyse_live_needs'),
                        ].join('\n'),
                      ),
                  ],
                ),
                _Group(
                  id: 'api_keys',
                  title: t('grp_keys'),
                  icon: Icons.key,
                  summary: switch (ApiKey.values.where(s.hasKey).length) {
                    0 => t('keys_none'),
                    final n => t('keys_count').replaceAll('{n}', '$n'),
                  },
                  children: [
                    _KeyField(
                      label: 'AssemblyAI',
                      k: ApiKey.assemblyai,
                      url: 'https://www.assemblyai.com/dashboard/api-keys',
                    ),
                    _KeyField(
                      label: 'Google Gemini',
                      k: ApiKey.gemini,
                      url: 'https://aistudio.google.com/app/apikey',
                    ),
                    _KeyField(
                      label: 'Anthropic Claude',
                      k: ApiKey.anthropic,
                      url: 'https://platform.claude.com/settings/keys',
                    ),
                    _KeyField(
                      label: 'OpenAI',
                      k: ApiKey.openai,
                      url: 'https://platform.openai.com/api-keys',
                    ),
                    const _OpenRouterConnect(),
                    _KeyField(
                      // Rebuilt when signing in replaces the key.
                      key: ValueKey(s.key(ApiKey.openrouter)),
                      label: 'OpenRouter',
                      k: ApiKey.openrouter,
                      url: 'https://openrouter.ai/settings/keys',
                    ),
                    if (!s.isFree)
                      _KeyField(
                        label: 'Soniox',
                        k: ApiKey.soniox,
                        url: 'https://console.soniox.com/',
                      ),
                  ],
                ),
                _Group(
                  id: 'cost',
                  title: t('cost_section'),
                  icon: Icons.savings_outlined,
                  children: [
                    const _UsageCard(),
                    if (s.isFree)
                      _NumberSetting(
                        key: const ValueKey('freeDailyRequests'),
                        label: t('free_limit'),
                        help: t('free_limit_help'),
                        value: Usage.instance.freeDailyRequests.toDouble(),
                        whole: true,
                        onSave: (v) => Usage.instance.setFreeDailyRequests(
                          v?.round() ?? 0,
                        ),
                      )
                    else ...[
                      _NumberSetting(
                        key: const ValueKey('monthlyBudget'),
                        label: t('monthly_budget'),
                        value: Usage.instance.monthlyBudget,
                        onSave: (v) => Usage.instance.setMonthlyBudget(v ?? 0),
                      ),
                      for (final p in {s.effectiveStt, s.effectiveLlm})
                        _NumberSetting(
                          key: ValueKey('credit_$p'),
                          label: t('credit_field')
                              .replaceAll('{p}', providerLabel(p)),
                          help: t('credit_help'),
                          value: Usage.instance.creditLeft(p),
                          onSave: (v) => Usage.instance.setCredit(p, v),
                        ),
                    ],
                    _NumberSetting(
                      key: const ValueKey('dailyMeetings'),
                      label: t('daily_meetings'),
                      value: Usage.instance.dailyMeetings.toDouble(),
                      whole: true,
                      onSave: (v) =>
                          Usage.instance.setDailyMeetings(v?.round() ?? 0),
                    ),
                  ],
                ),
                _Group(
                  id: 'models',
                  title: t('models'),
                  icon: Icons.memory,
                  children: [
                    _TextSetting(
                      label: 'Claude',
                      name: 'claudeModel',
                      value: s.claudeModel,
                    ),
                    _TextSetting(
                      label: 'Gemini',
                      name: 'geminiModel',
                      value: s.geminiModel,
                    ),
                    _TextSetting(
                      label: 'OpenAI',
                      name: 'openaiModel',
                      value: s.openaiModel,
                    ),
                    _TextSetting(
                      label: 'OpenRouter',
                      name: 'openrouterModel',
                      value: s.openrouterModel,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.bolt),
                      title: Text(t('fast_report')),
                      subtitle: Text(t('fast_report_desc')),
                      value: s.fastReport,
                      onChanged: (v) => s.setBool('fastReport', v),
                    ),
                    if (s.fastReport) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 4),
                        child: Text(
                          t('fast_models'),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      _TextSetting(
                        label: 'Claude',
                        name: 'claudeFastModel',
                        value: s.claudeFastModel,
                      ),
                      _TextSetting(
                        label: 'Gemini',
                        name: 'geminiFastModel',
                        value: s.geminiFastModel,
                      ),
                      _TextSetting(
                        label: 'OpenAI',
                        name: 'openaiFastModel',
                        value: s.openaiFastModel,
                      ),
                    ],
                  ],
                ),
                _Section(t('sec_meetings'), icon: Icons.mic_none),
                _Group(
                  id: 'recording',
                  title: t('recording_section'),
                  icon: Icons.mic,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('ask_before_record')),
                      subtitle: Text(t('ask_before_record_desc')),
                      value: s.askBeforeRecord,
                      onChanged: (v) => s.setBool('askBeforeRecord', v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('calendar_link')),
                      subtitle: Text(
                        t(
                          isAndroid
                              ? 'calendar_link_desc_android'
                              : 'calendar_link_desc_desktop',
                        ),
                      ),
                      value: s.calendarLink,
                      onChanged: (v) => _setCalendarLink(context, v),
                    ),
                    const _SoundSourceChoice(),
                    _Choice(
                      label: t('mic_mode'),
                      value: s.micMode,
                      options: {'room': t('mic_room'), 'near': t('mic_near')},
                      onChanged: (v) => s.set('micMode', v),
                      help: t('mic_${s.micMode}_desc'),
                    ),
                    _Choice(
                      label: t('audio_quality'),
                      value: s.audioQuality,
                      options: {
                        'standard': t('quality_standard'),
                        'high': t('quality_high'),
                      },
                      onChanged: (v) => s.set('audioQuality', v),
                    ),
                    if (isAndroid)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(t('bt_mic')),
                        subtitle: Text(t('bt_mic_desc')),
                        value: s.useBluetoothMic,
                        onChanged: (v) => s.setBool('useBluetoothMic', v),
                      ),
                    if (isAndroid) const _BatteryTile(),
                  ],
                ),
                _Group(
                  id: 'analysis',
                  title: t('analysis_section'),
                  icon: Icons.psychology,
                  children: [
                    _Choice(
                      label: t('analysis_mode'),
                      value: s.analysisMode,
                      options: {
                        'quick': t('mode_quick'),
                        'deep': t('mode_deep'),
                        'expert': t('mode_expert'),
                      },
                      onChanged: (v) => s.set('analysisMode', v),
                      help: t('mode_${s.analysisMode}_desc'),
                    ),
                    _Choice(
                      label: t('meeting_type'),
                      value: s.meetingType,
                      options: {for (final k in meetingTypes) k: t('type_$k')},
                      onChanged: (v) => s.set('meetingType', v),
                      help: t('meeting_type_help'),
                    ),
                    _TextSetting(
                      label: t('custom_template'),
                      name: 'customTemplate',
                      value: s.customTemplate,
                      maxLines: 5,
                      hint: t('custom_template_hint'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('auto_process')),
                      subtitle: Text(t('auto_process_desc')),
                      value: s.autoProcess,
                      onChanged: s.setAutoProcess,
                    ),
                  ],
                ),
                _Group(
                  id: 'voice',
                  title: t('grp_voice'),
                  icon: Icons.record_voice_over_outlined,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.groups_outlined),
                      title: Text(t('people')),
                      subtitle: Text(t('voice_where')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const PeopleScreen()),
                      ),
                    ),
                    const VoiceModelCard(),
                  ],
                ),
                _Group(
                  id: 'glossary',
                  title: t('grp_context'),
                  icon: Icons.menu_book,
                  children: [
                    _TextSetting(
                      label: t('glossary_hint'),
                      name: 'glossary',
                      value: s.glossary,
                      maxLines: 4,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.translate),
                      title: Text(t('dictionary')),
                      subtitle: Text(t('dict_settings_desc')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DictSourcesScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
                _Group(
                  id: 'learning',
                  title: t('learning_section'),
                  icon: Icons.school,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t('auto_glossary')),
                      subtitle: Text(t('auto_glossary_desc')),
                      value: s.autoGlossary,
                      onChanged: (v) => s.setBool('autoGlossary', v),
                    ),
                    _LearnedTile(
                      icon: Icons.auto_stories_outlined,
                      title: t('learned_terms'),
                      items: s.learnedTerms,
                      help: t('learned_terms_desc'),
                      onSave: (text) => s.setLearnedTerms(text.split('\n')),
                    ),
                    _LearnedTile(
                      icon: Icons.spellcheck,
                      title: t('learned_fixes'),
                      items: fixLines(s.learnedFixes).split('\n')
                        ..removeWhere((x) => x.isEmpty),
                      help: t('learned_fixes_desc'),
                      onSave: (text) => s.setLearnedFixes(parseFixLines(text)),
                    ),
                    _LearnedTile(
                      icon: Icons.translate,
                      title: t('term_meanings'),
                      items: [
                        for (final e in s.termMeanings.entries)
                          '${e.key} = ${e.value}',
                      ],
                      help: t('term_meanings_desc'),
                      onSave: (text) => s.setTermMeanings({
                        for (final line in text.split('\n'))
                          if (line.indexOf('=') case final i when i > 0)
                            line.substring(0, i).trim(): line
                                .substring(i + 1)
                                .trim(),
                      }),
                    ),
                    _LearnedTile(
                      icon: Icons.people_outline,
                      title: t('known_people'),
                      items: s.knownPeople,
                      help: t('learned_terms_desc'),
                      onSave: (text) => s.setKnownPeople(text.split('\n')),
                    ),
                    _LearnedTile(
                      icon: Icons.rate_review_outlined,
                      title: t('lessons'),
                      items: s.lessons,
                      help: t('lessons_desc'),
                      onSave: (text) => s.setLessons(text.split('\n')),
                    ),
                  ],
                ),
                _Section(t('sec_app'), icon: Icons.phone_android),
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
                    leading: Icon(
                      Icons.backup_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(
                      t('drive_backup'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    subtitle: SyncService.instance.connected
                        ? Text(SyncService.instance.email)
                        : null,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SyncScreen()),
                    ),
                  ),
                ),
                SectionTitle(t('about_section'), icon: Icons.info_outline),
                const _About(),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A heading over several groups: General, AI, Meetings, App.
class _Section extends StatelessWidget {
  const _Section(this.text, {required this.icon});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(
            text.toUpperCase(),
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(color: color, letterSpacing: 0.8),
          ),
        ],
      ),
    );
  }
}

/// A settings category that opens and closes, so the screen stays short.
/// Which groups are open is kept while the app runs.
class _Group extends StatelessWidget {
  const _Group({
    required this.id,
    required this.title,
    required this.icon,
    required this.children,
    this.summary,
  });

  final String id;
  final String title;
  final IconData icon;
  final List<Widget> children;

  /// One line under the title showing the current choice, so the main
  /// points can be read without opening the group.
  final String? summary;

  static const all = {
    'language',
    'ai',
    'cost',
    'recording',
    'analysis',
    'voice',
    'api_keys',
    'models',
    'glossary',
    'learning',
  };
  static final open = ValueNotifier<Set<String>>({});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isOpen = open.value.contains(id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('group_$id'),
            onTap: () => open.value = isOpen
                ? ({...open.value}..remove(id))
                : {...open.value, id},
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        if (summary != null && !isOpen)
                          Text(
                            summary!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: isOpen
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// Saves the two quick-switch languages. Picking the language already in
/// the other slot swaps the two. The language the next recording starts in
/// stays one of them.
Future<void> _setQuickLangs(String a, String b) async {
  final s = Settings.instance;
  if (a == b) {
    if (a != s.quickLangA) {
      b = s.quickLangA;
    } else {
      a = s.quickLangB;
    }
  }
  await s.set('quickLangA', a);
  await s.set('quickLangB', b);
  if (s.quickLang != a && s.quickLang != b) await s.set('quickLang', a);
}
