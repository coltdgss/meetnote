import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../platform.dart';
import '../services/learning.dart';
import '../services/recorder.dart';
import '../services/sync.dart';
import '../settings.dart';
import 'battery_guide.dart';
import 'dictionary_screen.dart';
import 'sync_screen.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(t('settings'))),
        body: Readable(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _Choice(
                  label: t('ui_lang'),
                  value: s.uiLang,
                  options: const {'vi': 'Tiếng Việt', 'ja': '日本語'},
                  onChanged: (v) => s.set('uiLang', v),
                ),
                _Choice(
                  label: t('meeting_lang'),
                  value: s.meetingLang,
                  options: {
                    'auto': t('lang_auto'),
                    'vi': t('lang_vi'),
                    'ja': t('lang_ja'),
                  },
                  onChanged: (v) => s.set('meetingLang', v),
                ),
                _Choice(
                  label: t('output_lang'),
                  value: s.outputLang,
                  options: {
                    'vi': t('lang_vi'),
                    'ja': t('lang_ja'),
                    'both': t('lang_both'),
                  },
                  onChanged: (v) => s.set('outputLang', v),
                ),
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
                SectionTitle(t('recording_section'), icon: Icons.mic),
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
                SectionTitle(t('analysis_section'), icon: Icons.psychology),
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
                  options: {
                    for (final k in const [
                      'general',
                      'project',
                      'sales',
                      'brainstorm',
                      'interview',
                      'training',
                      'negotiation',
                    ])
                      k: t('type_$k'),
                  },
                  onChanged: (v) => s.set('meetingType', v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('auto_process')),
                  subtitle: Text(t('auto_process_desc')),
                  value: s.autoProcess,
                  onChanged: s.setAutoProcess,
                ),
                SectionTitle(t('api_keys'), icon: Icons.key),
                _KeyField(label: 'AssemblyAI', k: ApiKey.assemblyai),
                _KeyField(label: 'Google Gemini', k: ApiKey.gemini),
                _KeyField(label: 'Anthropic Claude', k: ApiKey.anthropic),
                _KeyField(label: 'OpenAI', k: ApiKey.openai),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: Text(t('drive_backup')),
                  subtitle: SyncService.instance.connected
                      ? Text(SyncService.instance.email)
                      : null,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute(builder: (_) => const SyncScreen())),
                ),
                SectionTitle(t('models'), icon: Icons.memory),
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
                SectionTitle(t('glossary'), icon: Icons.menu_book),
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
                SectionTitle(t('learning_section'), icon: Icons.school),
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
    if (result != null) await onSave(result);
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
        helperMaxLines: 2,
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
  const _KeyField({required this.label, required this.k});
  final String label;
  final ApiKey k;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _c = TextEditingController(
    text: Settings.instance.key(widget.k) ?? '',
  );
  bool _hidden = true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await Settings.instance.setKey(widget.k, _c.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${widget.label}: ${t('key_saved')}')),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _c,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => _save(),
      onTapOutside: (_) {
        if (_c.text.trim() != (Settings.instance.key(widget.k) ?? '')) _save();
      },
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(
          Settings.instance.hasKey(widget.k)
              ? Icons.check_circle
              : Icons.radio_button_unchecked,
        ),
        suffixIcon: IconButton(
          icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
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
  });
  final String label;
  final String name;
  final String value;
  final int maxLines;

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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
