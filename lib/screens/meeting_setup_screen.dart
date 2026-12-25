import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../projects.dart';
import '../services/record_presets.dart';
import '../settings.dart';
import 'meeting_type_picker.dart';
import 'preset_cards.dart';
import 'projects_ui.dart';
import 'ready_tips.dart';
import 'record_setup.dart';
import 'settings_screen.dart' show micModeLabel;
import 'widgets.dart' show Readable;

/// The choices of the question before recording, reachable from Settings
/// without starting a recording. A card picks what the next recording starts
/// with: the usual settings or a saved set. The rows below change that one,
/// saved at once.
class MeetingSetupScreen extends StatefulWidget {
  const MeetingSetupScreen({super.key});

  @override
  State<MeetingSetupScreen> createState() => _MeetingSetupScreenState();
}

class _MeetingSetupScreenState extends State<MeetingSetupScreen> {
  Settings get _s => Settings.instance;

  /// The saved set the next recording starts with; null for the usual
  /// settings.
  RecordPreset? get _preset =>
      _s.presets.where((p) => p.id == _s.lastPreset).firstOrNull;

  @override
  void initState() {
    super.initState();
    // Project names, for sets that hold one.
    unawaited(
      ProjectStore.instance.load().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  /// The next recording starts in [lang]: the quick switch shows it, and
  /// the pack it needs is fetched.
  Future<void> _startIn(String lang) async {
    if (_s.quickLang != lang) await _s.set('quickLang', lang);
    unawaited(prefetchPackFor(lang));
  }

  Future<void> _use(RecordPreset? p) async {
    await _s.set('lastPreset', p?.id ?? '');
    await _startIn(p?.meetingLang ?? _s.meetingLang);
  }

  /// Saves the choices shown under a new name; the new set is then the one
  /// in use, ready to be changed.
  Future<void> _new() async {
    final typeName = t('type_${_type(_preset)}');
    final name = await askPresetName(
      context,
      initial: _s.presets.any((p) => p.name == typeName) ? '' : typeName,
    );
    if (name == null) return;
    final from = _preset;
    final p = RecordPreset(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      meetingType: _type(from),
      meetingLang: _lang(from),
      outputLang: _out(from),
      micMode: _mic(from),
      projectId: from?.projectId,
    );
    await _s.savePreset(p);
    await _use(p);
  }

  String _type(RecordPreset? p) => p?.meetingType ?? _s.meetingType;
  String _lang(RecordPreset? p) => p?.meetingLang ?? _s.quickLang;
  String _out(RecordPreset? p) => p?.outputLang ?? _s.outputLang;
  String _mic(RecordPreset? p) => p?.micMode ?? _s.micMode;

  Future<void> _setType(RecordPreset? p) async {
    final v = await pickMeetingType(context, _type(p));
    if (v == null) return;
    await (p == null
        ? _s.set('meetingType', v)
        : _s.savePreset(p.copyWith(meetingType: v)));
  }

  Future<void> _setLang(RecordPreset? p) async {
    final v = await pickMeetingLang(context, t('meeting_lang'), _lang(p));
    if (v == null) return;
    await (p == null
        ? _s.setMeetingLang(v)
        : _s.savePreset(p.copyWith(meetingLang: v)));
    await _startIn(v);
  }

  Future<void> _setOut(RecordPreset? p) async {
    final v = await pickChoice(
      context,
      t('output_lang'),
      outputLangOptions(),
      _out(p),
    );
    if (v == null) return;
    await (p == null
        ? _s.set('outputLang', v)
        : _s.savePreset(p.copyWith(outputLang: v)));
  }

  Future<void> _setMic(RecordPreset? p) async {
    final v = await pickChoice(context, t('mic_mode'), {
      for (final m in micModes) m: micModeLabel(m),
    }, _mic(p));
    if (v == null) return;
    await (p == null
        ? _s.set('micMode', v)
        : _s.savePreset(p.copyWith(micMode: v)));
  }

  Future<void> _setProject(RecordPreset p) async {
    final v = await pickProject(
      context,
      title: t('projects'),
      selected: p.projectId,
      noneLabel: t('project_none'),
    );
    if (v == null) return;
    await _s.savePreset(p.inProject(v.id));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _s,
    builder: (context, _) {
      final theme = Theme.of(context);
      final p = _preset;
      final outs = outputLangOptions();
      final tree = ProjectStore.instance.tree;
      return Scaffold(
        appBar: AppBar(title: Text(t('meeting_setup'))),
        body: Readable(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(t('meeting_setup_hint'), style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                PresetCards(
                  presets: _s.presets,
                  selected: p?.id,
                  onPick: _use,
                  onDefault: () => _use(null),
                  onNew: _new,
                  // Settings tells this page about it.
                  onChanged: () {},
                ),
                const SizedBox(height: 20),
                Text(
                  p?.name ?? t('meeting_setup_default'),
                  style: theme.textTheme.titleMedium,
                ),
                SetupOption(
                  icon: Icons.article_outlined,
                  label: t('meeting_type'),
                  value: t('type_${_type(p)}'),
                  onTap: () => _setType(p),
                ),
                SetupOption(
                  icon: Icons.record_voice_over_outlined,
                  label: t('meeting_lang'),
                  value: meetingLangName(_lang(p)),
                  onTap: () => _setLang(p),
                ),
                SetupOption(
                  icon: Icons.translate,
                  label: t('output_lang'),
                  value: outs[_out(p)] ?? _out(p),
                  onTap: () => _setOut(p),
                ),
                SetupOption(
                  icon: Icons.mic_none,
                  label: t('mic_mode'),
                  value: micModeLabel(_mic(p)),
                  onTap: () => _setMic(p),
                ),
                if (p != null && openProjects().isNotEmpty)
                  SetupOption(
                    icon: Icons.folder_outlined,
                    label: t('projects'),
                    value: openProjects().contains(p.projectId)
                        ? tree.pathLabel(p.projectId)
                        : t('project_none'),
                    onTap: () => _setProject(p),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
