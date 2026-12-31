part of '../settings_screen.dart';

/// The topics of the settings menu. Each knows its title, the one-line
/// summary shown in the menu, and the widgets of its page: the main
/// choices first, the less used ones under "Advanced".
enum _PageId {
  ai(Icons.auto_awesome),
  language(Icons.translate),
  recording(Icons.mic),
  minutes(Icons.description_outlined),
  people(Icons.groups_outlined),
  backup(Icons.cloud_upload_outlined),
  about(Icons.info_outline);

  const _PageId(this.icon);
  final IconData icon;

  String get title => switch (this) {
    ai => t(isPlayEdition ? 'plan_page' : 'page_ai'),
    language => t('grp_language'),
    recording => t('recording_section'),
    minutes => t('page_minutes'),
    people => t('page_people'),
    backup => t('drive_backup'),
    about => t('about_section'),
  };

  void open(BuildContext context, {bool openAdvanced = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => this == backup
            ? const SyncScreen()
            : _SettingsPage(this, openAdvanced: openAdvanced),
      ),
    );
  }

  String summary() {
    final s = Settings.instance;
    switch (this) {
      case ai:
        if (isPlayEdition) return planSummary();
        return [
          if (s.isFree) t('plan_free_short'),
          {
            providerLabel(s.effectiveStt),
            providerLabel(s.effectiveLlm),
          }.join(' + '),
          switch (ApiKey.values.where(s.hasKey).length) {
            0 => t('keys_none'),
            final n => t('keys_count').replaceAll('{n}', '$n'),
          },
        ].join(' · ');
      case language:
        return [
          t('sum_meeting').replaceAll('{l}', meetingLangName(s.meetingLang)),
          t('sum_output').replaceAll('{l}', reportLangName(s.outputLang)),
        ].join(' · ');
      case recording:
        return [
          t('mic_${s.micMode}_short'),
          t('sum_live').replaceAll('{p}', _liveLabel(s)),
        ].join(' · ');
      case minutes:
        return [
          t('mode_${s.analysisMode}'),
          t('type_${s.meetingType}'),
        ].join(' · ');
      case people:
        return t('sum_people')
            .replaceAll('{terms}', '${s.learnedTerms.length}')
            .replaceAll('{people}', '${s.knownPeople.length}');
      case backup:
        return SyncService.instance.connected
            ? SyncService.instance.email
            : t('sum_backup_off');
      case about:
        return '${t('version')} ${versionLabel()}';
    }
  }

  /// What "Advanced" holds, shown while it is closed.
  String advancedSummary() => switch (this) {
    ai => t('adv_ai'),
    recording => t('adv_recording'),
    minutes => t('adv_minutes'),
    people => t('adv_people'),
    _ => '',
  };

  List<Widget> basic(BuildContext context) => switch (this) {
    ai => isPlayEdition ? planSettings(context) : _aiBasic(context),
    language => _languageBasic(context),
    recording => _recordingBasic(context),
    minutes => _minutesBasic(context),
    people => _peopleBasic(context),
    backup => const [],
    about => [
      const _About(),
      _legalCenterTile(context),
      _legalTile(context),
      _hintsTile(context),
    ],
  };

  List<Widget> advanced(BuildContext context) => switch (this) {
    ai => isPlayEdition ? const [] : _aiAdvanced(context),
    recording => _recordingAdvanced(context),
    minutes => _minutesAdvanced(),
    people => _peopleAdvanced(),
    _ => const [],
  };
}

/// Every setting by name, for the search box.
List<_SearchEntry> _searchIndex() {
  final s = Settings.instance;
  _SearchEntry e(String label, _PageId page, [bool advanced = false]) =>
      (label: label, page: page, advanced: advanced);
  final basicKeys = _neededProviders(s);
  return [
    if (isPlayEdition)
      e(t('plan_page'), _PageId.ai)
    else ...[
      e(t('plan'), _PageId.ai),
      if (!s.isFree) e(t('preset_pick'), _PageId.ai),
      e(t('cost_section'), _PageId.ai),
      for (final p in _keyProviders)
        e(
          t('api_key_for').replaceAll('{p}', providerLabel(p)),
          _PageId.ai,
          !basicKeys.contains(p),
        ),
      if (!s.isFree) ...[
        e(t('stt_provider'), _PageId.ai, true),
        e(t('llm_provider'), _PageId.ai, true),
        e(t('llm_auto_switch'), _PageId.ai, true),
        e(t('monthly_budget'), _PageId.ai, true),
      ] else
        e(t('free_limit'), _PageId.ai, true),
      e(t('daily_meetings'), _PageId.ai, true),
      e(t('models'), _PageId.ai, true),
      e(t('fast_report'), _PageId.ai, true),
    ],
    e(t('ui_lang'), _PageId.language),
    e(t('meeting_lang'), _PageId.language),
    e(t('output_lang'), _PageId.language),
    e(t('meeting_setup'), _PageId.recording),
    e(t('mic_mode'), _PageId.recording),
    e(t('live_stt'), _PageId.recording),
    e(t('ask_before_record'), _PageId.recording),
    if (isAndroid && !isPlayEdition) e(t('call_rec'), _PageId.recording),
    if (!isPlayEdition) e(t('consent_check'), _PageId.recording, true),
    e(t('ready_tips'), _PageId.recording, true),
    e(t('legal_center'), _PageId.about),
    if (isAndroid) e(t('rem_setting'), _PageId.recording, true),
    e(t('legal_guide'), _PageId.about),
    e(t('spot_again'), _PageId.about),
    e(t('auto_process'), _PageId.recording),
    e(t('lang_packs'), _PageId.language),
    e(t('sound_source'), _PageId.recording, true),
    e(t('audio_quality'), _PageId.recording, true),
    if (isAndroid) e(t('bt_mic'), _PageId.recording, true),
    if (isAndroid) e(t('battery_title'), _PageId.recording, true),
    e(t('calendar_link'), _PageId.recording, true),
    e(t('analysis_mode'), _PageId.minutes),
    e(t('meeting_type'), _PageId.minutes),
    if (!s.isFree) e(t('analyse_when'), _PageId.minutes),
    e(t('ai_default'), _PageId.minutes),
    e(t('ai_default_app'), _PageId.minutes),
    e(t('ai_prompts'), _PageId.minutes),
    e(t('mark_title'), _PageId.minutes),
    e(t('custom_template'), _PageId.minutes, true),
    e(t('people'), _PageId.people),
    e(t('read_title'), _PageId.people),
    e(t('ctx_title'), _PageId.people),
    e(t('ctx_weekly'), _PageId.people),
    e(t('glossary_hint'), _PageId.people),
    if (!isPlayEdition) e(t('dictionary'), _PageId.people),
    if (voicePrintsAllowed) e(t('voice_model'), _PageId.people, true),
    e(t('auto_glossary'), _PageId.people, true),
    e(t('learned_terms'), _PageId.people, true),
    e(t('learned_fixes'), _PageId.people, true),
    e(t('term_meanings'), _PageId.people, true),
    e(t('known_people'), _PageId.people, true),
    e(t('lessons'), _PageId.people, true),
    e(t('drive_backup'), _PageId.backup),
    e(t('version'), _PageId.about),
    e(t('bug_report'), _PageId.about),
  ];
}

const _keyProviders = [
  'assemblyai',
  'gemini',
  'claude',
  'openai',
  'openrouter',
  'soniox',
];

const _keyUrls = {
  'assemblyai': 'https://www.assemblyai.com/dashboard/api-keys',
  'gemini': 'https://aistudio.google.com/app/apikey',
  'claude': 'https://platform.claude.com/settings/keys',
  'openai': 'https://platform.openai.com/api-keys',
  'openrouter': 'https://openrouter.ai/settings/keys',
  'soniox': 'https://console.soniox.com/',
};

/// The services the current choices use, whose keys the AI page shows
/// first. Other keys wait under "Advanced".
List<String> _neededProviders(Settings s) {
  if (s.isFree) return const ['gemini'];
  return {
    s.sttProvider,
    s.llmProvider,
    if (const {'gemini', 'assemblyai', 'soniox'}.contains(s.liveStt)) s.liveStt,
  }.toList()..sort(
    (a, b) => _keyProviders.indexOf(a).compareTo(_keyProviders.indexOf(b)),
  );
}

List<Widget> _keyFields(Settings s, Iterable<String> providers) => [
  for (final p in providers) ...[
    if (p == 'openrouter') const _OpenRouterConnect(),
    _KeyField(
      // Rebuilt when signing in to OpenRouter replaces the key.
      key: p == 'openrouter' ? ValueKey(s.key(ApiKey.openrouter)) : null,
      label: providerLabel(p),
      k: Settings.keyFor(p),
      url: _keyUrls[p]!,
    ),
  ],
];

String _liveLabel(Settings s) => switch (s.liveStt) {
  'off' => t('live_off'),
  'local' => t('live_local'),
  final p => providerLabel(s.isFree ? 'gemini' : p),
};

List<Widget> _aiBasic(BuildContext context) {
  final s = Settings.instance;
  final small = Theme.of(context).textTheme.bodySmall;
  return [
    _Segments(
      label: t('plan'),
      value: s.plan,
      options: {'free': t('plan_free_short'), 'paid': t('plan_paid_short')},
      onChanged: (v) => s.set('plan', v),
      help: t('plan_${s.plan}_desc'),
    ),
    if (!s.isFree) const _Presets(),
    if (!s.isFree && s.liveStt == 'local') const _HeardOnDevice(),
    for (final (chosen, used) in [
      (s.sttProvider, s.effectiveStt),
      (s.llmProvider, s.effectiveLlm),
    ])
      if (!s.isFree && chosen != used)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            t('plan_auto_note').replaceAll('{p}', providerLabel(used)),
            style: small,
          ),
        ),
    _Heading(t('keys_needed')),
    ..._keyFields(s, _neededProviders(s)),
    _Heading(t('cost_section')),
    const _UsageCard(),
  ];
}

/// The chosen service hears nothing while on-device transcription is on and
/// the language's pack is there: says so, with a way to use the service.
class _HeardOnDevice extends StatelessWidget {
  const _HeardOnDevice();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Settings.instance,
    builder: (_, _) => _card(),
  );

  Widget _card() {
    final s = Settings.instance;
    final p = s.effectiveStt;
    if (!s.hasKey(Settings.keyFor(p))) return const SizedBox.shrink();
    final name = providerLabel(p);
    return Card(
      key: const ValueKey('heard_on_device'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('heard_on_device').replaceAll('{p}', name)),
            TextButton(
              key: const ValueKey('hear_with_service'),
              onPressed: () => s.set('liveStt', p),
              child: Text(
                t('hear_with_service')
                    .replaceAll('{p}', name)
                    .replaceAll('{cost}', fmtUsd(livePerHour(p))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<Widget> _aiAdvanced(BuildContext context) {
  final s = Settings.instance;
  final theme = Theme.of(context);
  final needed = _neededProviders(s);
  return [
    if (!s.isFree) ...[
      _Choice(
        label: t('stt_provider'),
        value: s.sttProvider,
        options: const {
          'assemblyai': 'AssemblyAI',
          'soniox': 'Soniox',
          'gemini': 'Google Gemini',
        },
        onChanged: (v) => s.set('sttProvider', v),
        help: [
          t('stt_${s.sttProvider}_note'),
          if (s.liveStt == 'local') t('stt_local_first'),
        ].join('\n'),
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
            t(
              'llm_order_note',
            ).replaceAll('{list}', s.llmChain.map(providerLabel).join(' → ')),
            style: theme.textTheme.bodySmall,
          ),
        ),
    ],
    _Heading(t('other_keys')),
    ..._keyFields(s, [
      for (final p in _keyProviders)
        if (!needed.contains(p) && (p != 'soniox' || !s.isFree)) p,
    ]),
    _Heading(t('limits')),
    if (s.isFree)
      _NumberSetting(
        key: const ValueKey('freeDailyRequests'),
        label: t('free_limit'),
        help: t('free_limit_help'),
        value: Usage.instance.freeDailyRequests.toDouble(),
        whole: true,
        onSave: (v) => Usage.instance.setFreeDailyRequests(v?.round() ?? 0),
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
          label: t('credit_field').replaceAll('{p}', providerLabel(p)),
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
      onSave: (v) => Usage.instance.setDailyMeetings(v?.round() ?? 0),
    ),
    _Heading(t('models')),
    _TextSetting(label: 'Claude', name: 'claudeModel', value: s.claudeModel),
    _TextSetting(label: 'Gemini', name: 'geminiModel', value: s.geminiModel),
    _TextSetting(label: 'OpenAI', name: 'openaiModel', value: s.openaiModel),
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
        child: Text(t('fast_models'), style: theme.textTheme.labelLarge),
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
      _TextSetting(
        label: 'OpenRouter',
        name: 'openrouterFastModel',
        value: s.openrouterFastModel,
      ),
    ],
  ];
}

List<Widget> _languageBasic(BuildContext context) {
  final s = Settings.instance;
  return [
    _Choice(
      label: t('ui_lang'),
      value: s.uiLang,
      options: {'system': t('lang_system'), ...languageOptions},
      onChanged: (v) => s.set('uiLang', v),
    ),
    LangField(
      key: const ValueKey('set-meeting-lang'),
      label: t('meeting_lang'),
      value: meetingLangName(s.meetingLang),
      help: t('meeting_lang_help'),
      onTap: () async {
        final v = await pickMeetingLang(
          context,
          t('meeting_lang'),
          s.meetingLang,
        );
        if (v != null) await s.setMeetingLang(v);
      },
    ),
    const SizedBox(height: 8),
    // People look for the packs next to the languages they speak.
    _langPacksTile(context),
    const SizedBox(height: 8),
    LangField(
      key: const ValueKey('set-output-lang'),
      label: t('output_lang'),
      value: reportLangName(s.outputLang),
      onTap: () async {
        final v = await pickReportLang(context, s.outputLang);
        if (v != null) await s.set('outputLang', v);
      },
    ),
    const SizedBox(height: 16),
  ];
}

Widget _langPacksTile(BuildContext context) => ListTile(
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.download_for_offline_outlined),
  title: Text(t('lang_packs')),
  subtitle: Text(t('lang_packs_short')),
  trailing: const Icon(Icons.chevron_right),
  onTap: () =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const LanguagePacksScreen())),
);

Widget _meetingSetupTile(BuildContext context) => ListTile(
  key: const ValueKey('meeting_setup'),
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.tune),
  title: Text(t('meeting_setup')),
  subtitle: Text(t('meeting_setup_sub')),
  trailing: const Icon(Icons.chevron_right),
  onTap: () =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const MeetingSetupScreen())),
);

Widget _callGuideTile(BuildContext context) => ListTile(
  key: const ValueKey('call_guide'),
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.phone_in_talk_outlined),
  title: Text(t('call_rec')),
  subtitle: Text(t('call_rec_short')),
  trailing: const Icon(Icons.chevron_right),
  onTap: () =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const CallGuideScreen())),
);

/// Name of microphone mode [m], marked when it is the recommended one.
String micModeLabel(String m) => m == recommendedMicMode
    ? '${t('mic_$m')} · ${t('recommended')}'
    : t('mic_$m');

/// Where speech becomes text in the commercial edition: online with a plan
/// that has it, or on the device.
Widget _playLive(Settings s) {
  final online = Account.instance.hasOnline;
  final now = s.liveStt == 'off'
      ? 'off'
      : online && s.onlineListen
      ? 'online'
      : 'local';
  return _Choice(
    label: t('live_stt'),
    value: now,
    options: {
      'off': t('live_off'),
      'local': t('live_local'),
      if (online) 'online': t('live_online'),
    },
    onChanged: (v) async {
      await s.set('liveStt', v == 'off' ? 'off' : 'local');
      if (online && v != 'off') await s.setBool('onlineListen', v == 'online');
    },
    help: t(
      now == 'online' && !Account.instance.isPremium
          ? 'live_online_desc_plus'
          : 'live_${now}_desc',
    ),
  );
}

List<Widget> _recordingBasic(BuildContext context) {
  final s = Settings.instance;
  return [
    _meetingSetupTile(context),
    const SizedBox(height: 12),
    _Choice(
      label: t('mic_mode'),
      value: s.micMode,
      options: {for (final m in micModes) m: micModeLabel(m)},
      onChanged: (v) => s.set('micMode', v),
      help: t('mic_${s.micMode}_desc'),
    ),
    const MicTile(always: true),
    if (isPlayEdition)
      _playLive(s)
    else
      _Choice(
        label: t('live_stt'),
        value: s.isFree && s.liveStt != 'off' && s.liveStt != 'local'
            ? 'gemini'
            : s.liveStt,
        options: {
          'off': t('live_off'),
          'local': t('live_local'),
          'gemini': 'Google Gemini',
          if (!s.isFree) ...{'assemblyai': 'AssemblyAI', 'soniox': 'Soniox'},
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
                    providerLabel(s.isFree ? 'gemini' : s.liveStt),
                  ),
              ].join('\n'),
      ),
    if (s.liveStt == 'local') _langPacksTile(context),
    if (isAndroid && !isPlayEdition) _callGuideTile(context),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(t('ask_before_record')),
      subtitle: Text(t('ask_before_record_desc')),
      value: s.askBeforeRecord,
      onChanged: (v) => s.setBool('askBeforeRecord', v),
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(t('auto_process')),
      subtitle: Text(t('auto_process_desc')),
      value: s.autoProcess,
      onChanged: s.setAutoProcess,
    ),
  ];
}

List<Widget> _recordingAdvanced(BuildContext context) {
  final s = Settings.instance;
  return [
    const _SoundSourceInfo(),
    _Choice(
      label: t('audio_quality'),
      value: s.audioQuality,
      options: {'standard': t('quality_standard'), 'high': t('quality_high')},
      onChanged: (v) => s.set('audioQuality', v),
      help: s.audioQuality == 'high' ? t('quality_live_note') : null,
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
    if (s.liveStt != 'local') _langPacksTile(context),
    if (s.liveStt != 'local' && s.liveStt != 'off')
      SwitchListTile(
        key: const ValueKey('offline_local'),
        contentPadding: EdgeInsets.zero,
        title: Text(t('offline_local')),
        subtitle: Text(t('offline_local_desc')),
        value: s.offlineLocal,
        onChanged: (v) => s.setBool('offlineLocal', v),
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
    if (!isPlayEdition)
      SwitchListTile(
        key: const ValueKey('consent_check'),
        contentPadding: EdgeInsets.zero,
        title: Text(t('consent_check')),
        subtitle: Text(t('consent_check_desc')),
        value: s.consentCheck,
        onChanged: (v) => s.setBool('consentCheck', v),
      ),
    SwitchListTile(
      key: const ValueKey('ready_tips_switch'),
      contentPadding: EdgeInsets.zero,
      title: Text(t('ready_tips')),
      subtitle: Text(t('ready_tips_desc')),
      value: s.readyTips,
      onChanged: (v) => s.setBool('readyTips', v),
    ),
    if (isAndroid)
      ListenableBuilder(
        listenable: Reminders.instance,
        builder: (context, _) => SwitchListTile(
          key: const ValueKey('habit_reminders'),
          contentPadding: EdgeInsets.zero,
          title: Text(t('rem_setting')),
          subtitle: Text(t('rem_setting_desc')),
          value: Reminders.instance.on,
          onChanged: Reminders.instance.setOn,
        ),
      ),
  ];
}

/// What is sent to an AI app without asking: tap to choose, the cross goes
/// back to asking each time.
Widget _keptTile({
  required String name,
  required IconData icon,
  required String title,
  required String? kept,
  required VoidCallback onTap,
}) => ListTile(
  key: ValueKey('kept_$name'),
  contentPadding: EdgeInsets.zero,
  leading: Icon(icon),
  title: Text(title),
  subtitle: Text(kept ?? t('ai_ask')),
  trailing: kept == null
      ? const Icon(Icons.chevron_right)
      : IconButton(
          tooltip: t('ai_ask'),
          icon: const Icon(Icons.close),
          onPressed: () => Settings.instance.set(name, ''),
        ),
  onTap: onTap,
);

List<Widget> _minutesBasic(BuildContext context) {
  final s = Settings.instance;
  return [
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
    if (!s.isFree)
      _Choice(
        label: t('analyse_when'),
        value: s.liveNotes ? 'live' : 'after',
        options: {'live': t('analyse_live'), 'after': t('analyse_after')},
        onChanged: (v) => s.setBool('liveNotes', v == 'live'),
        help: [
          t(s.liveNotes ? 'live_notes_desc' : 'analyse_after_desc'),
          if (s.liveNotes && s.liveStt == 'off') t('analyse_live_needs'),
        ].join('\n'),
      ),
    _keptTile(
      name: 'aiReport',
      icon: Icons.checklist,
      title: t('ai_default'),
      kept: switch (keptAiReport()) {
        final r? => t(r.nameKey),
        null => null,
      },
      onTap: () => pickAiReport(context, keep: true, lang: s.outputLang),
    ),
    _keptTile(
      name: 'aiApp',
      icon: Icons.send_outlined,
      title: t('ai_default_app'),
      kept: keptAiApp()?.name,
      onTap: () async {
        final apps = await aiAppChoices();
        if (context.mounted) await pickAiApp(context, apps, keep: true);
      },
    ),
    ListTile(
      key: const ValueKey('ai_prompts'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.edit_note),
      title: Text(t('ai_prompts')),
      subtitle: Text(t('ai_prompts_desc')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => managePrompts(context, s.outputLang),
    ),
    ListenableBuilder(
      listenable: Account.instance,
      builder: (context, _) {
        final may = mayHideExportMark();
        const icon = Icon(Icons.branding_watermark_outlined);
        // Without a plan the row leads to the plans.
        if (!may && !Account.instance.isSubscribed) {
          return ListTile(
            key: const ValueKey('export_mark'),
            contentPadding: EdgeInsets.zero,
            leading: icon,
            title: Text(t('mark_title')),
            subtitle: Text(t('mark_locked')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PlansScreen()),
            ),
          );
        }
        return SwitchListTile(
          key: const ValueKey('export_mark'),
          contentPadding: EdgeInsets.zero,
          secondary: icon,
          title: Text(t('mark_title')),
          subtitle: Text(t(may ? 'mark_desc' : 'mark_locked')),
          value: exportMarkOn,
          onChanged: may ? (v) => s.setBool('exportMark', v) : null,
        );
      },
    ),
  ];
}

List<Widget> _minutesAdvanced() {
  final s = Settings.instance;
  return [
    _TextSetting(
      label: t('custom_template'),
      name: 'customTemplate',
      value: s.customTemplate,
      maxLines: 5,
      hint: t('custom_template_hint'),
    ),
  ];
}

List<Widget> _peopleBasic(BuildContext context) {
  return [
    ListTile(
      key: const ValueKey('my_context'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.badge_outlined),
      title: Text(t('ctx_title')),
      subtitle: Text(
        contextSummary(Settings.instance.myContext),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openMyContext(context),
    ),
    ListTile(
      key: const ValueKey('read_aloud'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.record_voice_over_outlined),
      title: Text(t('read_title')),
      subtitle: Text(t('read_short')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ReadAloudScreen())),
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.groups_outlined),
      title: Text(t('people')),
      subtitle: Text(t('voice_where')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const PeopleScreen())),
    ),
    if (!isPlayEdition)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.translate),
        title: Text(t('dictionary')),
        subtitle: Text(t('dict_settings_desc')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const DictSourcesScreen())),
      ),
  ];
}

/// The user's own note for the AI, on the page "My context".
Widget glossaryField() => _TextSetting(
  label: t('glossary_hint'),
  name: 'glossary',
  value: Settings.instance.glossary,
  maxLines: 4,
);

List<Widget> _peopleAdvanced() {
  final s = Settings.instance;
  return [
    const VoiceModelCard(),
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
      items: [for (final e in s.termMeanings.entries) '${e.key} = ${e.value}'],
      help: t('term_meanings_desc'),
      onSave: (text) => s.setTermMeanings({
        for (final line in text.split('\n'))
          if (line.indexOf('=') case final i when i > 0)
            line.substring(0, i).trim(): line.substring(i + 1).trim(),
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
  ];
}

/// Opens the terms of use, the privacy policy and the accepted version.
Widget _legalCenterTile(BuildContext context) => ListTile(
  key: const ValueKey('legal_center'),
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.policy_outlined),
  title: Text(t('legal_center')),
  subtitle: Text(t('legal_center_desc')),
  trailing: const Icon(Icons.chevron_right),
  onTap: () =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const LegalCenterScreen())),
);

/// Shows the guided tips (screens/spotlight.dart) once more.
Widget _hintsTile(BuildContext context) => ListTile(
  key: const ValueKey('hints_again'),
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.assistant_outlined),
  title: Text(t('spot_again')),
  onTap: () async {
    final messenger = ScaffoldMessenger.of(context);
    await Settings.instance.resetHints();
    messenger.showSnackBar(SnackBar(content: Text(t('spot_again_done'))));
  },
);

/// Opens the guide to recording lawfully.
Widget _legalTile(BuildContext context) => ListTile(
  key: const ValueKey('legal_guide'),
  contentPadding: EdgeInsets.zero,
  leading: const Icon(Icons.gavel_outlined),
  title: Text(t('legal_guide')),
  subtitle: Text(t('legal_guide_desc')),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => openLegalGuide(context),
);
