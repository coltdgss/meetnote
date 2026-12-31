import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../playback.dart';
import '../drive_backup.dart';
import '../widgets/player_bar.dart';
import '../export.dart';
import '../i18n.dart';
import '../langs.dart';
import '../widgets/lang_picker.dart';
import '../legal.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';
import '../prompts.dart';
import '../settings.dart';
import '../store.dart';
import '../transcriber.dart';
import '../words.dart';
import '../stats.dart';
import 'words_screen.dart';
import 'search_screen.dart';
import 'packs_screen.dart';
import 'templates_screen.dart';

class MeetingScreen extends StatefulWidget {
  const MeetingScreen({
    super.key,
    required this.meeting,
    this.offerTranscribe = false,
  });
  final Meeting meeting;
  final bool offerTranscribe;

  @override
  State<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends State<MeetingScreen> {
  Meeting get m => widget.meeting;
  List<Segment> _segs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    TranscribeJob.current.addListener(_onJob);
    _load().then((_) {
      if (widget.offerTranscribe && _segs.isEmpty) _transcribe();
    });
  }

  @override
  void dispose() {
    TranscribeJob.current.removeListener(_onJob);
    final now = LinePlayer.i.now.value;
    if (now != null && now.meeting.id == m.id) LinePlayer.i.stop();
    // Edits made here go to the backup too.
    Backup.i.run();
    super.dispose();
  }

  void _onJob() {
    if (TranscribeJob.current.value == null) _load();
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final s = await Store.i.transcript(m);
    if (!mounted) return;
    setState(() {
      _segs = s;
      _loading = false;
    });
  }

  bool get _jobHere => TranscribeJob.current.value?.meeting.id == m.id;

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------- transcription ----------

  Future<void> _transcribe() async {
    if (TranscribeJob.current.value != null) {
      _snack(t('meeting.busy'));
      return;
    }
    if (Store.i.audioParts(m).isEmpty) {
      _snack(t('meeting.no_audio'));
      return;
    }
    final os = await Native.osSpeech();
    if (!mounted) return;
    final Map<String, Engine>? plan;
    if (m.multiLanguage) {
      plan = await _multiPlan(os);
    } else {
      final e = await _pickEngine(os);
      plan = e == null ? null : {m.language: e};
    }
    if (plan == null) return;
    if (_segs.isNotEmpty && mounted) {
      final ok = await _confirm(
        t('meeting.retranscribe_title'),
        t('meeting.retranscribe_body'),
        t('meeting.retranscribe_yes'),
      );
      if (!ok) return;
    }
    TranscribeJob.start(m, plan).catchError((Object e) {
      _snack(t('meeting.transcribe_failed', {'e': e}));
    });
    setState(() {});
  }

  void _openPacks() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const PacksScreen()),
      );

  Future<void> _askPhone(Lang lang) async {
    final ok = await Native.osDownload(lang.locale);
    _snack(ok
        ? t('meeting.os_downloading', {'lang': lang.name})
        : t('meeting.os_download_failed', {'lang': lang.name}));
  }

  /// Meetings in several languages: shows the engine each language will use
  /// and what is missing, then transcribes them all in one go.
  Future<Map<String, Engine>?> _multiPlan(OsSpeech os) {
    final plan = autoPlan(m, os);
    final missing = m.languagesUsed.where((l) => !plan.containsKey(l)).toList();
    return showModalBottomSheet<Map<String, Engine>>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(t('meeting.multi_title', {'n': m.languagesUsed.length})),
              subtitle: Text(t('meeting.multi_hint')),
            ),
            for (final code in m.languagesUsed)
              () {
                final lang = langOf(code);
                final e = plan[code];
                final p = suggestPack(code);
                return ListTile(
                  leading: Icon(e == null
                      ? Icons.error_outline
                      : e == Engine.os
                          ? Icons.phone_android
                          : Icons.memory),
                  title: Text(lang.name),
                  subtitle: Text(e != null
                      ? engineLabel(e)
                      : os.canDownload(lang.locale)
                          ? t('meeting.os_download_hint')
                          : p != null
                              ? t('meeting.get_pack_hint', {'size': sizeLabel(p.bytes)})
                              : t('meeting.no_engine')),
                  trailing: e != null
                      ? null
                      : os.canDownload(lang.locale)
                          ? TextButton(
                              onPressed: () {
                                Navigator.pop(c);
                                _askPhone(lang);
                              },
                              child: Text(t('setup.lang_ask_phone')),
                            )
                          : p != null
                              ? TextButton(
                                  onPressed: () {
                                    Navigator.pop(c);
                                    _openPacks();
                                  },
                                  child: Text(t('setup.get_pack')),
                                )
                              : null,
                );
              }(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: missing.isEmpty ? () => Navigator.pop(c, plan) : null,
                icon: const Icon(Icons.subtitles),
                label: Text(missing.isEmpty
                    ? t('meeting.transcribe')
                    : t('meeting.multi_missing', {
                        'langs': missing.map((l) => langOf(l).name).join(', '),
                      })),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<Engine?> _pickEngine(OsSpeech os) async {
    final engines = enginesFor(m.language, os);
    final lang = langOf(m.language);
    return showModalBottomSheet<Engine>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(t('meeting.transcribe_lang', {'lang': lang.name})),
              subtitle: Text(t('meeting.on_device')),
            ),
            for (final e in engines)
              ListTile(
                leading: Icon(e == Engine.os ? Icons.phone_android : Icons.memory),
                title: Text(engineLabel(e)),
                subtitle: e == engines.first ? Text(t('meeting.recommended')) : null,
                onTap: () => Navigator.pop(c, e),
              ),
            if (engines.isEmpty)
              ListTile(
                title: Text(t('meeting.no_engine')),
              ),
            if (!os.has(lang.locale) && os.canDownload(lang.locale))
              ListTile(
                leading: const Icon(Icons.download),
                title: Text(t('meeting.os_download', {'lang': lang.name})),
                subtitle: Text(t('meeting.os_download_hint')),
                onTap: () async {
                  Navigator.pop(c);
                  final ok = await Native.osDownload(lang.locale);
                  _snack(ok
                      ? t('meeting.os_downloading', {'lang': lang.name})
                      : t('meeting.os_download_failed', {'lang': lang.name}));
                },
              ),
            if (engines.where((e) => e != Engine.os).isEmpty &&
                suggestPack(m.language) != null)
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: Text(t('meeting.get_pack', {'pack': suggestPack(m.language)!.title})),
                subtitle: Text(t('meeting.get_pack_hint', {
                  'size': sizeLabel(suggestPack(m.language)!.bytes),
                })),
                onTap: () {
                  Navigator.pop(c);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PacksScreen()),
                  );
                },
              ),
            if (!Packs.installed(packSpeaker))
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: Text(t('meeting.want_speakers')),
                subtitle: Text(t('meeting.get_speaker_pack', {
                  'pack': packSpeaker.title,
                  'size': sizeLabel(packSpeaker.bytes),
                })),
                onTap: () {
                  Navigator.pop(c);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PacksScreen()),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  // ---------- editing ----------

  Future<void> _editSegment(int i) async {
    final ctl = TextEditingController(text: _segs[i].text);
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('meeting.edit_segment', {'time': clock(_segs[i].start)})),
        content: TextField(controller: ctl, maxLines: null, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, _relangToken),
            child: Text(t('meeting.relang', {'lang': langOf(m.segLang(_segs[i])).name})),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('meeting.cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctl.text),
            child: Text(t('meeting.save')),
          ),
        ],
      ),
    );
    if (text == _relangToken) return _relang(i);
    if (text == null || text == _segs[i].text) return;
    final before = _segs[i].text;
    setState(() => _segs[i].text = text);
    await Stats.add(StatKey.manualEdits, lang: m.segLang(_segs[i]));
    await Store.i.saveTranscript(m, _segs);
    final fix = fixFromEdit(before, text);
    if (fix != null && mounted) await _offerFix(fix);
  }

  /// After a hand edit: keep the change in the dictionary, for this project
  /// or all meetings, so the app makes it by itself next time, and make it
  /// now on the other lines of this meeting.
  Future<void> _offerFix(WordFix fix) async {
    final project = m.project.trim();
    final where = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('fix.title')),
        content: Text(t('fix.body', {'from': fix.from, 'to': fix.to})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('fix.no'))),
          if (project.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(c, project),
              child: Text(t('fix.project', {'project': project})),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ''),
            child: Text(t('fix.all')),
          ),
        ],
      ),
    );
    if (where == null) return;
    await Words.put(where, withFix(Words.of(where), fix));
    await Stats.add(StatKey.fixesSaved);
    final (fixed, n) = applyWordsTo(_segs, withFix(WordList(), fix));
    if (n > 0) {
      await Store.i.saveTranscript(m, fixed);
      setState(() => _segs = fixed);
    }
    _snack(n > 0 ? t('fix.saved_more', {'n': n}) : t('fix.saved'));
  }

  static const _relangToken = '\u0000relang';
  int? _redoing;

  /// Transcribes one line again in another language, for when the language
  /// button was pressed late or not at all.
  Future<void> _relang(int i) async {
    final seg = _segs[i];
    final current = m.segLang(seg);
    final quick = <String>{...Settings.myLanguages, ...m.languagesUsed};
    final lang = await pickMeetingLanguage(
      context,
      selected: current,
      top: quick.toList(),
      header: t('meeting.relang_title', {'time': clock(seg.start)}),
      headerHint: t('meeting.relang_hint'),
    );
    if (lang == null || !mounted) return;
    final os = await Native.osSpeech();
    final engines = enginesFor(lang, os);
    if (engines.isEmpty) {
      _snack(t('meeting.relang_no_engine', {'lang': langOf(lang).name}));
      return;
    }
    setState(() => _redoing = i);
    try {
      final text = await TranscribeJob.redoSegment(m, seg, lang, engines.first);
      if (text.isEmpty) {
        _snack(t('meeting.relang_empty', {'lang': langOf(lang).name}));
        return;
      }
      seg
        ..text = text
        ..lang = lang;
      if (!m.languagesUsed.contains(lang)) {
        m.extraLanguages.add(lang);
        await Store.i.save(m);
      }
      await Store.i.saveTranscript(m, _segs);
    } catch (e) {
      _snack(t('meeting.transcribe_failed', {'e': e}));
    } finally {
      if (mounted) setState(() => _redoing = null);
    }
  }

  Future<void> _renameSpeakers() async {
    final ids = {for (final s in _segs) s.speaker}..remove(0);
    if (ids.isEmpty) {
      _snack(t('meeting.no_speakers'));
      return;
    }
    final ctls = {
      for (final id in ids.toList()..sort())
        id: TextEditingController(text: m.speakerNames[id] ?? ''),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('meeting.name_speakers')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in ctls.entries)
                TextField(
                  controller: e.value,
                  decoration: InputDecoration(labelText: t('meeting.speaker_n', {'n': e.key})),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('meeting.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('meeting.save'))),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in ctls.entries) {
      final v = e.value.text.trim();
      if (v.isEmpty) {
        m.speakerNames.remove(e.key);
      } else {
        m.speakerNames[e.key] = v;
      }
    }
    await Store.i.save(m);
    setState(() {});
  }

  Future<void> _renameMeeting() async {
    final name = TextEditingController(text: m.name);
    final project = TextEditingController(text: m.project);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('meeting.rename')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: InputDecoration(labelText: t('meeting.name'))),
            TextField(controller: project, decoration: InputDecoration(labelText: t('meeting.project'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('meeting.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('meeting.save'))),
        ],
      ),
    );
    if (ok != true) return;
    m.name = name.text.trim();
    m.project = project.text.trim();
    await Store.i.save(m);
    await Store.i.rename(m);
    setState(() {});
  }

  /// Runs the user's word list and fixes over the transcript. The engine's
  /// original stays untouched, so this can be undone with "restore".
  Future<void> _applyWords() async {
    final words = Words.forMeeting(m);
    if (words.isEmpty) {
      _snack(t('meeting.words_empty'));
      return;
    }
    final (fixed, n) = applyWordsTo(_segs, words);
    if (n == 0) {
      _snack(t('meeting.words_none'));
      return;
    }
    for (var i = 0; i < fixed.length; i++) {
      if (fixed[i].text != _segs[i].text) {
        await Stats.add(StatKey.autoFixes, lang: m.segLang(_segs[i]));
      }
    }
    await Store.i.saveTranscript(m, fixed);
    setState(() => _segs = fixed);
    _snack(t('meeting.words_applied', {'n': n}));
  }

  Future<void> _restoreOriginal() async {
    final ok = await _confirm(
      t('meeting.restore_title'),
      t('meeting.restore_body'),
      t('meeting.restore_yes'),
    );
    if (!ok) return;
    final s = await Store.i.restoreOriginal(m);
    setState(() => _segs = s);
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('meeting.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  // ---------- sharing ----------

  Future<void> _export(ExportFormat f) async {
    if (_segs.isEmpty) {
      _snack(t('meeting.nothing_to_export'));
      return;
    }
    try {
      final path = await exportFile(m, _segs, f);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], subject: m.name),
      );
    } catch (e) {
      _snack(t('meeting.export_failed', {'format': formatLabel(f), 'e': e}));
    }
  }

  Future<void> _sendToAi() async {
    if (_segs.isEmpty) {
      _snack(t('meeting.nothing_to_send'));
      return;
    }
    final templates = await Prompts.load();
    final apps = await Native.aiApps();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _SendToAiSheet(
        meeting: m,
        segs: _segs,
        templates: templates,
        apps: apps,
        onEditTemplates: () {
          Navigator.pop(c);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TemplatesScreen()),
          );
        },
      ),
    );
  }

  // ---------- view ----------

  @override
  Widget build(BuildContext context) {
    final job = _jobHere ? TranscribeJob.current.value : null;
    return Scaffold(
      bottomNavigationBar: const PlayerBar(),
      appBar: AppBar(
        title: m.name.isEmpty
            ? Text(t('meeting.untitled'))
            : Text(m.name, textDirection: textDirOf(m.name)),
        actions: [
          IconButton(
            tooltip: m.project.trim().isEmpty ? t('search.title') : t('search.in_project'),
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SearchScreen(
                  project: m.project.trim().isEmpty ? null : m.project.trim(),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: t('meeting.send_ai'),
            icon: const Icon(Icons.auto_awesome),
            onPressed: _sendToAi,
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'transcribe':
                  await _transcribe();
                case 'speakers':
                  await _renameSpeakers();
                case 'rename':
                  await _renameMeeting();
                case 'original':
                  await _restoreOriginal();
                case 'words':
                  await _applyWords();
                case 'clean':
                  m.cleanAudio = !m.cleanAudio;
                  await Store.i.save(m);
                  setState(() {});
                  _snack(m.cleanAudio ? t('mic.clean_on') : t('mic.clean_off'));
                case 'words_edit':
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => WordsScreen(project: m.project)),
                  );
                default:
                  final f = ExportFormat.values.byName(v);
                  await _export(f);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'transcribe', child: Text(t('meeting.menu_transcribe'))),
              CheckedPopupMenuItem(
                value: 'clean',
                checked: m.cleanAudio,
                child: Text(t('mic.clean')),
              ),
              PopupMenuItem(value: 'speakers', child: Text(t('meeting.name_speakers'))),
              PopupMenuItem(value: 'rename', child: Text(t('meeting.menu_rename'))),
              if (_segs.isNotEmpty)
                PopupMenuItem(value: 'words', child: Text(t('meeting.menu_words'))),
              PopupMenuItem(value: 'words_edit', child: Text(t('meeting.menu_words_edit'))),
              if (Store.i.hasOriginal(m))
                PopupMenuItem(value: 'original', child: Text(t('meeting.menu_restore'))),
              const PopupMenuDivider(),
              for (final f in ExportFormat.values)
                PopupMenuItem(value: f.name, child: Text(t('meeting.export_as', {'format': formatLabel(f)}))),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _infoBar(),
          if (job != null) _progress(job),
          Expanded(child: _body(job != null)),
        ],
      ),
    );
  }

  Widget _infoBar() {
    final parts = [
      clock(m.durationSec),
      m.languagesUsed.map((l) => langOf(l).name).join(', '),
      if (m.project.isNotEmpty) m.project,
      if (m.engine.isNotEmpty) enginesText(m.engine),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(parts.join(' · '), style: Theme.of(context).textTheme.bodySmall),
      ),
    );
  }

  Widget _progress(TranscribeJob job) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: job.progress,
            builder: (_, v, _) => LinearProgressIndicator(value: v > 0 ? v : null),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<String>(
                  valueListenable: job.message,
                  builder: (_, v, _) => Text(t('meeting.transcribing', {'status': v})),
                ),
              ),
              TextButton(onPressed: job.cancel, child: Text(t('meeting.stop'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _body(bool working) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_segs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                working
                    ? t('meeting.will_show')
                    : m.status == 'failed'
                        ? t('meeting.last_failed')
                        : t('meeting.not_transcribed'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (!working)
                FilledButton.icon(
                  onPressed: _transcribe,
                  icon: const Icon(Icons.subtitles),
                  label: Text(t('meeting.transcribe')),
                ),
            ],
          ),
        ),
      );
    }
    final marks = langMarks(m, _segs);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      itemCount: _segs.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, j) {
        if (j == 0) {
          return Text(noticeAccuracy, style: Theme.of(context).textTheme.bodySmall);
        }
        final i = j - 1;
        final s = _segs[i];
        final who = m.speakerLabel(s.speaker);
        final mark = marks[i];
        return InkWell(
          onTap: _redoing == null ? () => _editSegment(i) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (mark != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Chip(
                    avatar: const Icon(Icons.translate, size: 16),
                    label: Text(langOf(mark).name),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (_redoing == i) const LinearProgressIndicator(),
              Row(
                children: [
                  Text(
                    [clock(s.start), if (who.isNotEmpty) who].join(' · '),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                  ),
                  IconButton(
                    tooltip: t('play.from_here'),
                    visualDensity: VisualDensity.compact,
                    iconSize: 20,
                    icon: const Icon(Icons.play_circle_outline),
                    onPressed: () => LinePlayer.i.playFrom(m, s.start),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              // Each line keeps its own language's direction, so Vietnamese
              // reads from the left in the Arabic app and Arabic from the
              // right in the Vietnamese one.
              SizedBox(
                width: double.infinity,
                child: SelectableText(s.text, textDirection: textDirOf(s.text)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SendToAiSheet extends StatefulWidget {
  const _SendToAiSheet({
    required this.meeting,
    required this.segs,
    required this.templates,
    required this.apps,
    required this.onEditTemplates,
  });
  final Meeting meeting;
  final List<Segment> segs;
  final List<PromptTemplate> templates;
  final List<String> apps;
  final VoidCallback onEditTemplates;

  @override
  State<_SendToAiSheet> createState() => _SendToAiSheetState();
}

class _SendToAiSheetState extends State<_SendToAiSheet> {
  int _pick = 0;
  late final TextEditingController _prompt;

  @override
  void initState() {
    super.initState();
    _prompt = TextEditingController(
      text: widget.templates.isEmpty ? '' : widget.templates.first.text,
    );
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<String> _file() =>
      exportFile(widget.meeting, widget.segs, ExportFormat.txt);

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _prompt.text));
  }

  Future<void> _sendTo(String package) async {
    final path = await _file();
    await _copy();
    final ok = await Native.shareTo(package, path, _prompt.text);
    if (!ok) await _shareAny(path);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _shareAny([String? path]) async {
    final p = path ?? await _file();
    await _copy();
    await SharePlus.instance.share(
      ShareParams(files: [XFile(p)], text: _prompt.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tpl = widget.templates;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t('meeting.ai_title'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(t('meeting.ai_explain')),
            const SizedBox(height: 8),
            Text(
              noticeSendOut,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (i, p) in tpl.indexed)
                  ChoiceChip(
                    label: Text(p.title),
                    selected: _pick == i,
                    onSelected: (_) => setState(() {
                      _pick = i;
                      _prompt.text = p.text;
                    }),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.edit, size: 18),
                  label: Text(t('meeting.edit_templates')),
                  onPressed: widget.onEditTemplates,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _prompt,
              maxLines: 5,
              minLines: 3,
              decoration: InputDecoration(
                labelText: t('meeting.prompt_label'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            for (final pkg in widget.apps)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.icon(
                  onPressed: () => _sendTo(pkg),
                  icon: const Icon(Icons.send),
                  label: Text(t('meeting.open_app', {'app': aiAppNames[pkg] ?? pkg})),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                await _shareAny();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.share),
              label: Text(t('meeting.other_apps')),
            ),
          ],
        ),
      ),
    );
  }
}
