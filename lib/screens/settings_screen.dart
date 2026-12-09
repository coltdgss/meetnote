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
import 'people_screen.dart';
import 'sync_screen.dart';
import 'widgets.dart';
import '../languages.dart';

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
                _Group(
                  id: 'language',
                  title: t('grp_language'),
                  icon: Icons.translate,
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
                      label: t('output_lang'),
                      value: s.outputLang,
                      options: {...languageOptions, 'both': t('lang_both')},
                      onChanged: (v) => s.set('outputLang', v),
                    ),
                  ],
                ),
                _Group(
                  id: 'ai',
                  title: t('grp_ai'),
                  icon: Icons.auto_awesome_outlined,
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
                  id: 'recording',
                  title: t('recording_section'),
                  icon: Icons.mic,
                  children: [
                    _Choice(
                      label: t('live_stt'),
                      value: s.isFree && s.liveStt != 'off'
                          ? 'gemini'
                          : s.liveStt,
                      options: {
                        'off': t('live_off'),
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
                              t('live_${s.isFree ? 'gemini' : s.liveStt}_desc'),
                              if (s.effectiveLive == null)
                                t('live_no_key').replaceAll(
                                  '{p}',
                                  providerLabel(
                                    s.isFree ? 'gemini' : s.liveStt,
                                  ),
                                ),
                            ].join('\n'),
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
                  id: 'api_keys',
                  title: t('grp_keys'),
                  icon: Icons.key,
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
                    if (!s.isFree)
                      _KeyField(
                        label: 'Soniox',
                        k: ApiKey.soniox,
                        url: 'https://console.soniox.com/',
                      ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.backup_outlined),
                      title: Text(t('drive_backup')),
                      subtitle: SyncService.instance.connected
                          ? Text(SyncService.instance.email)
                          : null,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SyncScreen()),
                      ),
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

/// A settings category that opens and closes, so the screen stays short.
/// Which groups are open is kept while the app runs.
class _Group extends StatelessWidget {
  const _Group({
    required this.id,
    required this.title,
    required this.icon,
    required this.children,
  });

  final String id;
  final String title;
  final IconData icon;
  final List<Widget> children;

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
                    child: Text(title, style: theme.textTheme.titleMedium),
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

/// One list the app learned, with an editor (one item per line).
class _LearnedTile extends StatelessWidget {
  const _LearnedTile({
    required this.icon,
    required this.title,
    required this.items,
    required this.help,
    required this.onSave,
  });
  final IconData icon;
  final String title;
  final List<String> items;
  final String help;
  final Future<void> Function(String) onSave;

  Future<void> _edit(BuildContext context) async {
    final c = TextEditingController(text: items.join('\n'));
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: c,
            maxLines: 12,
            minLines: 6,
            decoration: InputDecoration(
              helperText: help,
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(t('clear_all')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    disposeAfterDialog(c);
    if (result == null) return;
    // Clearing a whole list someone built up over time asks once more.
    if (result.isEmpty && items.isNotEmpty) {
      if (!context.mounted) return;
      final ok = await confirmAction(
        context,
        t('clear_all_confirm'),
        action: t('clear_all'),
        destructive: true,
      );
      if (!ok) return;
    }
    await onSave(result);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text('$title (${items.length})'),
    subtitle: items.isEmpty
        ? null
        : Text(
            items.take(6).join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _edit(context),
  );
}

/// Turns the calendar link on (asking for access) or off.
Future<void> _setCalendarLink(BuildContext context, bool on) async {
  final s = Settings.instance;
  final messenger = ScaffoldMessenger.of(context);
  if (!on) {
    await s.setBool('calendarLink', false);
    await CalendarService.instance.disconnect();
    return;
  }
  String? problem;
  try {
    if (!await CalendarService.instance.connect()) problem = 'calendar_denied';
  } on DesktopAuthException catch (e) {
    problem = switch (e.code) {
      'not_setup' => 'calendar_not_setup',
      'canceled' => 'calendar_denied',
      _ => 'calendar_failed',
    };
  } catch (e) {
    debugPrint('calendar connect failed: $e');
    problem = 'calendar_failed';
  }
  if (problem != null) {
    messenger.showSnackBar(SnackBar(content: Text(t(problem))));
    return;
  }
  await s.setBool('calendarLink', true);
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.help,
  });
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;
  final String? help;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      // Long labels must shrink on narrow screens instead of overflowing.
      isExpanded: true,
      initialValue: options.containsKey(value) ? value : options.keys.first,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 8,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final e in options.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

class _KeyField extends StatefulWidget {
  const _KeyField({required this.label, required this.k, required this.url});
  final String label;
  final ApiKey k;

  /// The provider's page where the user creates a key.
  final String url;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _c = TextEditingController(
    text: Settings.instance.key(widget.k) ?? '',
  );
  bool _hidden = true;
  bool _checking = false;

  bool get _changed =>
      _c.text.trim() != (Settings.instance.key(widget.k) ?? '');

  @override
  void dispose() {
    // Nothing is saved without the Save button.
    _c.dispose();
    super.dispose();
  }

  /// Saves what was typed, only when the user presses Save. Clearing a
  /// saved key asks first.
  Future<void> _save() async {
    if (!_changed) return;
    final had = Settings.instance.hasKey(widget.k);
    if (_c.text.trim().isEmpty && had) {
      final ok = await confirmAction(
        context,
        t('key_remove_confirm').replaceAll('{x}', widget.label),
        action: t('delete'),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await Settings.instance.setKey(widget.k, _c.text);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${widget.label}: ${t('key_saved')}')),
    );
  }

  void _revert() =>
      setState(() => _c.text = Settings.instance.key(widget.k) ?? '');

  /// Checks the key in the box, saved or not; saving stays the user's choice.
  Future<void> _check() async {
    final key = _c.text.trim();
    if (key.isEmpty || !mounted) return;
    setState(() => _checking = true);
    String msg;
    try {
      await checkApiKey(widget.k, key).timeout(const Duration(seconds: 20));
      msg = '${widget.label}: ${t('key_ok')}';
      if (_changed) msg += ' ${t('key_ok_unsaved')}';
    } catch (e) {
      msg = '${widget.label}: ${friendlyError('$e')}';
    }
    if (!mounted) return;
    setState(() => _checking = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 8)),
      );
  }

  Future<void> _openKeyPage() async {
    final ok = await launchUrl(
      Uri.parse(widget.url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.url)));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(),
        if (_changed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t('key_unsaved'),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
                TextButton(onPressed: _revert, child: Text(t('cancel'))),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: Text(t('save')),
                ),
              ],
            ),
          ),
        TextButton.icon(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          onPressed: _openKeyPage,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(t('key_get').replaceAll('{x}', widget.label)),
        ),
      ],
    ),
  );

  Widget _field() => TextField(
    controller: _c,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: widget.label,
      border: const OutlineInputBorder(),
      prefixIcon: Icon(
        Settings.instance.hasKey(widget.k)
            ? Icons.check_circle
            : Icons.radio_button_unchecked,
      ),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_c.text.trim().isNotEmpty)
            _checking
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: t('key_check'),
                    icon: const Icon(Icons.wifi_protected_setup),
                    onPressed: _check,
                  ),
          IconButton(
            icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ],
      ),
    ),
  );
}

class _TextSetting extends StatefulWidget {
  const _TextSetting({
    required this.label,
    required this.name,
    required this.value,
    this.maxLines = 1,
    this.hint,
  });
  final String label;
  final String name;
  final String value;
  final int maxLines;
  final String? hint;

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    if (_c.text != widget.value) Settings.instance.set(widget.name, _c.text);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _c,
      maxLines: widget.maxLines,
      autocorrect: false,
      onSubmitted: (_) => _save(),
      onTapOutside: (_) => _save(),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        hintMaxLines: 6,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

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
                  if (!isPlayEdition) const _UpdateButton(),
                  const _BugReportButton(),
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
        ShareParams(files: [XFile(tmp.path)], subject: 'MeetNote bug report'),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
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

/// Looks for a newer app on GitHub and offers its download page.
class _UpdateButton extends StatefulWidget {
  const _UpdateButton();

  @override
  State<_UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<_UpdateButton> {
  bool _checking = false;

  Future<void> _check() async {
    final messenger = ScaffoldMessenger.of(context);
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

String fmtUsd(double v) {
  if (v > 0 && v < 0.01) return '<\$0.01';
  return '\$${v.toStringAsFixed(2)}';
}

String fmtHours(double h) => h.isInfinite ? '∞' : h.toStringAsFixed(1);

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Suggested pairs of speech-to-text and analysis providers.
const presets = [
  (id: 'balanced', stt: 'assemblyai', llm: 'gemini'),
  (id: 'quality', stt: 'assemblyai', llm: 'claude'),
  (id: 'gemini', stt: 'gemini', llm: 'gemini'),
  (id: 'openai', stt: 'assemblyai', llm: 'openai'),
];

/// Ready-made combinations with their cost per meeting hour and the keys
/// they need; tapping one sets both providers.
class _Presets extends StatelessWidget {
  const _Presets();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('presets'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final p in presets)
            Builder(
              builder: (context) {
                final selected =
                    s.sttProvider == p.stt && s.llmProvider == p.llm;
                final cost =
                    defaultCostPerHour(p.stt, s.modelFor(p.stt), 'stt') +
                    defaultCostPerHour(p.llm, s.modelFor(p.llm), 'llm');
                final missing = [
                  for (final x in {p.stt, p.llm})
                    if (!s.hasKey(Settings.keyFor(x))) providerLabel(x),
                ];
                return Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  color: selected ? theme.colorScheme.primaryContainer : null,
                  child: ListTile(
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(t('preset_${p.id}')),
                    subtitle: Text(
                      '${t('preset_${p.id}_desc')}\n'
                      '${t('cost_per_hour_short').replaceAll('{cost}', fmtUsd(cost))}'
                      '${missing.isEmpty ? '' : ' · ${t('preset_needs_key').replaceAll('{p}', missing.join(', '))}'}',
                    ),
                    isThreeLine: true,
                    onTap: () async {
                      await s.set('sttProvider', p.stt);
                      await s.set('llmProvider', p.llm);
                    },
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// What has been used and what is left: free requests today, or money
/// spent this month, the budget and each provider's credit in hours of
/// meetings.
class _UsageCard extends StatelessWidget {
  const _UsageCard();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final u = Usage.instance;
    final lines = <String>[];
    if (s.isFree) {
      final left = u.freeRequestsLeft;
      lines.add(
        t('free_today')
            .replaceAll('{used}', '${u.freeDailyRequests - left}')
            .replaceAll('{limit}', '${u.freeDailyRequests}')
            .replaceAll('{meetings}', '${left ~/ 3}')
            .replaceAll('{time}', _hhmm(nextFreeReset())),
      );
    } else {
      final perHour = s.costPerHour();
      lines.add(
        t('month_spent')
            .replaceAll('{spent}', fmtUsd(u.spentThisMonth))
            .replaceAll('{today}', fmtUsd(u.spentToday)),
      );
      lines.add(t('cost_per_hour').replaceAll('{cost}', fmtUsd(perHour)));
      final left = u.budgetLeft;
      if (left != null) {
        lines.add(
          t('budget_left')
              .replaceAll('{left}', fmtUsd(left))
              .replaceAll('{hours}', fmtHours(Usage.hoursFor(left, perHour))),
        );
      }
      final n = DateTime.now();
      for (final p in {s.effectiveStt, s.effectiveLlm}) {
        final c = u.creditLeft(p);
        final name = providerLabel(p);
        lines.add(
          c == null
              ? t('credit_spent')
                    .replaceAll('{p}', name)
                    .replaceAll(
                      '{spent}',
                      fmtUsd(u.spentSince(DateTime(n.year, n.month), p)),
                    )
              : t('credit_left')
                    .replaceAll('{p}', name)
                    .replaceAll('{left}', fmtUsd(c))
                    .replaceAll(
                      '{hours}',
                      fmtHours(
                        Usage.hoursFor(
                          c,
                          u.costPerHour(p, s.listCostPerHour(p)),
                        ),
                      ),
                    ),
        );
      }
    }
    lines.add(
      t('meetings_today').replaceAll('{n}', '${u.meetingsToday}') +
          (u.dailyMeetings > 0 ? ' / ${u.dailyMeetings}' : ''),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(l, style: Theme.of(context).textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }
}

/// A number typed by the user; empty saves null.
class _NumberSetting extends StatefulWidget {
  const _NumberSetting({
    super.key,
    required this.label,
    required this.value,
    required this.onSave,
    this.help,
    this.whole = false,
  });
  final String label;
  final double? value;
  final Future<void> Function(double?) onSave;
  final String? help;
  final bool whole;

  @override
  State<_NumberSetting> createState() => _NumberSettingState();
}

class _NumberSettingState extends State<_NumberSetting> {
  late final _c = TextEditingController(text: _text(widget.value));
  late String _saved = _c.text;

  String _text(double? v) {
    if (v == null) return '';
    if (widget.whole || v == v.roundToDouble()) return '${v.round()}';
    return v.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final text = _c.text.trim().replaceAll(',', '.');
    if (text == _saved) return;
    _saved = text;
    widget.onSave(text.isEmpty ? null : double.tryParse(text));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _c,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.whole),
      onSubmitted: (_) => _save(),
      onTapOutside: (_) => _save(),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.help,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// Microphone, device sound (online meetings and classes) or both. Hidden
/// choices stay hidden on devices that cannot record their own sound.
class _SoundSourceChoice extends StatelessWidget {
  const _SoundSourceChoice();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: SystemAudio.instance.supported(),
    builder: (context, snap) {
      if (!snap.hasData) return const SizedBox.shrink();
      final s = Settings.instance;
      final ok = snap.data ?? false;
      final source = ok ? s.audioSource : 'mic';
      final where = isAndroid ? 'android' : 'win';
      return _Choice(
        label: t('sound_source'),
        value: source,
        options: {
          'mic': t('source_mic'),
          if (ok) ...{'system': t('source_system'), 'both': t('source_both')},
        },
        onChanged: (v) => s.set('audioSource', v),
        help: !ok
            ? t('source_unsupported')
            : source == 'mic'
            ? t('source_mic_desc')
            : t('source_${source}_desc_$where'),
      );
    },
  );
}
