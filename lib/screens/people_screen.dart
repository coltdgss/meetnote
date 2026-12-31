import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../services/mic_devices.dart';
import '../services/mic_watch.dart';
import '../services/people.dart';
import '../services/recorder.dart';
import '../services/voice_engine.dart';
import '../settings.dart';
import '../voice_scripts.dart';
import 'widgets.dart';
import '../languages.dart';

/// Saved people and their voice samples.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  final _store = PeopleStore.instance;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _store.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _add() async {
    final name = await askPersonName(context);
    if (name == null) return;
    final p = await _store.add(name);
    await Settings.instance.learnPeople([p.name]);
    if (mounted) await openPerson(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('people'))),
      body: Readable(
        child: ListenableBuilder(
          listenable: _store,
          builder: (context, _) => _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    8,
                    12,
                    MediaQuery.paddingOf(context).bottom + 96,
                  ),
                  children: [
                    if (voicePrintsAllowed) const VoiceModelCard(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                      child: Text(
                        t('people_hint'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    for (final p in _store.people)
                      Card(
                        child: ListTile(
                          leading: PersonAvatar(id: p.id, name: p.name),
                          title: Text(p.name),
                          subtitle: voicePrintsAllowed || p.note.isNotEmpty
                              ? Text(
                                  [
                                    if (p.note.isNotEmpty) p.note,
                                    if (voicePrintsAllowed)
                                      p.embeddings.isEmpty
                                          ? t('no_voice')
                                          : t('voice_count').replaceAll(
                                              '{n}',
                                              '${p.embeddings.length}',
                                            ),
                                  ].join(' · '),
                                )
                              : null,
                          trailing: !voicePrintsAllowed
                              ? null
                              : Icon(
                                  p.embeddings.isEmpty
                                      ? Icons.mic_none
                                      : Icons.graphic_eq,
                                  color: p.embeddings.isEmpty
                                      ? Theme.of(context).colorScheme.outline
                                      : Theme.of(context).colorScheme.primary,
                                ),
                          onTap: () => openPerson(context, p),
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Center(child: Watermark()),
                  ],
                ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.person_add_alt),
        label: Text(t('add_person')),
      ),
    );
  }
}

Future<void> openPerson(BuildContext context, Person p) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => PersonScreen(person: p)));

/// Asks for a name; returns null when cancelled or empty.
Future<String?> askPersonName(
  BuildContext context, {
  String initial = '',
}) async {
  final c = TextEditingController(text: initial);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t('add_person')),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: t('person_name')),
        onSubmitted: (_) => Navigator.pop(ctx, true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t('save')),
        ),
      ],
    ),
  );
  final name = c.text.trim();
  disposeAfterDialog(c);
  return ok == true && name.isNotEmpty ? name : null;
}

/// Model status, download button and the on/off switch.
class VoiceModelCard extends StatefulWidget {
  const VoiceModelCard({super.key});

  @override
  State<VoiceModelCard> createState() => _VoiceModelCardState();
}

class _VoiceModelCardState extends State<VoiceModelCard> {
  final _engine = VoiceEngine.instance;
  bool? _ready;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final r = await _engine.ready();
    if (mounted) setState(() => _ready = r);
  }

  Future<void> _download() async {
    setState(() => _error = null);
    try {
      await _engine.download();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_engine, s]),
      builder: (context, _) {
        final progress = _engine.downloading;
        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.graphic_eq, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t('voice_model'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (_ready == true)
                      Switch(
                        value: s.voiceMatch,
                        onChanged: (v) => s.setBool('voiceMatch', v),
                      )
                    else if (_ready == false && progress == null)
                      // Long in some languages and with large text.
                      Flexible(
                        child: FilledButton.tonal(
                          onPressed: _download,
                          child: Text('${t('download')} 28 MB'),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _ready == true
                      ? t('voice_model_ready')
                      : t('voice_model_missing'),
                  style: theme.textTheme.bodySmall,
                ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 8),
                    child: LinearProgressIndicator(value: progress),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ErrorNote(_error!),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One person: name, note and voice samples.
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.person});
  final Person person;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  late final _name = TextEditingController(text: widget.person.name);
  late final _note = TextEditingController(text: widget.person.note);
  final _store = PeopleStore.instance;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _saveFields() async {
    final p = widget.person;
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (name == p.name && _note.text.trim() == p.note) return;
    p.name = name;
    p.note = _note.text.trim();
    await _store.update(p);
    await Settings.instance.learnPeople([name]);
  }

  Future<void> _record() async {
    if (!await VoiceEngine.instance.ready()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('needs_model_first'))));
      return;
    }
    if (!mounted) return;
    final path = await recordVoiceSample(context);
    if (path == null) return;
    setState(() => _busy = true);
    try {
      final emb = await VoiceEngine.instance.embedWav(path);
      await _store.addPrint(
        widget.person,
        VoicePrint(
          embedding: emb,
          source: 'sample',
          createdAt: DateTime.now(),
          file: path,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('sample_saved'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(sayError(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Voice samples hidden while their Undo is offered.
  final _removing = <VoicePrint>{};

  /// Hides the sample at once and deletes it only if Undo is not pressed.
  void _removeSample(Person p, VoicePrint v) {
    setState(() => _removing.add(v));
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    messenger
        .showSnackBar(
          SnackBar(
            content: Text(t('sample_removed')),
            action: SnackBarAction(label: t('undo'), onPressed: () {}),
          ),
        )
        .closed
        .then((reason) async {
          if (reason == SnackBarClosedReason.action) {
            if (mounted) setState(() => _removing.remove(v));
            return;
          }
          await _store.removePrint(p, v);
          _removing.remove(v);
          if (mounted) setState(() {});
        });
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('delete_person_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.remove(widget.person);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final theme = Theme.of(context);
    return PopScope(
      onPopInvokedWithResult: (_, _) => _saveFields(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(p.name),
          actions: [
            IconButton(
              tooltip: t('delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
          ],
        ),
        body: Readable(
          child: ListenableBuilder(
            listenable: _store,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: PersonAvatar(id: p.id, name: p.name, size: 72),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: t('person_name')),
                  onEditingComplete: _saveFields,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _note,
                  decoration: InputDecoration(labelText: t('person_note')),
                  onEditingComplete: _saveFields,
                ),
                if (voicePrintsAllowed) ...[
                  SectionTitle(t('voice_samples'), icon: Icons.graphic_eq),
                  if (p.prints.isEmpty)
                    Text(t('no_voice'), style: theme.textTheme.bodySmall),
                  for (final v in p.prints.reversed)
                    if (!_removing.contains(v))
                      Card(
                        child: ListTile(
                          leading: Icon(
                            v.source == 'sample'
                                ? Icons.mic
                                : Icons.groups_outlined,
                          ),
                          title: Text(
                            v.source == 'sample'
                                ? t('sample_from_app')
                                : '${t('sample_from_meeting')}: ${v.note}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(fmtDate(v.createdAt)),
                          trailing: IconButton(
                            tooltip: t('delete'),
                            icon: const Icon(Icons.close),
                            onPressed: () => _removeSample(p, v),
                          ),
                        ),
                      ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _record,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.mic),
                    label: Text(t('record_sample')),
                  ),
                  if (p.prints.length < 2)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        t('sample_more_hint'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 12),
                  const VoiceModelCard(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Records a voice sample as 16 kHz WAV. Returns its path, or null. With
/// [text] the user reads that instead of a passage of their choice; [path]
/// is where the file goes, else with the samples of people.
Future<String?> recordVoiceSample(
  BuildContext context, {
  String? text,
  String? path,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _SampleDialog(text: text, path: path),
);

class _SampleDialog extends StatefulWidget {
  const _SampleDialog({this.text, this.path});
  final String? text;
  final String? path;

  @override
  State<_SampleDialog> createState() => _SampleDialogState();
}

class _SampleDialogState extends State<_SampleDialog> {
  static const _max = 30;
  // A sentence to read can be short.
  late final _min = widget.text == null ? 5 : 2;
  final _rec = AudioRecorder();
  final _mics = MicLister();
  final _watch = Stopwatch();
  Timer? _tick;
  StreamSubscription<Amplitude>? _amp;
  double _level = 0;
  String? _path;
  String? _error;
  late String _lang = defaultScriptLang(
    Settings.instance.meetingLang,
    Settings.instance.effectiveUiLang,
  );
  int _idx = 0;
  bool _tips = false;

  @override
  void dispose() {
    _tick?.cancel();
    _amp?.cancel();
    _rec.dispose();
    _mics.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!await _rec.hasPermission()) {
      setState(() => _error = t('mic_denied_settings'));
      return;
    }
    final path = widget.path ?? await PeopleStore.instance.newSamplePath();
    final s = Settings.instance;
    final mic = chooseMic(
      await _mics.list(limit: const Duration(seconds: 3)),
      choice: s.micDevice,
    );
    await _rec.start(
      MeetingRecorder.sampleConfig(
        micMode: s.micMode,
        bluetooth: micOverBluetooth(mic),
        device: mic,
      ),
      path: path,
    );
    _amp = _rec
        .onAmplitudeChanged(const Duration(milliseconds: 120))
        .listen(
          (a) => setState(() => _level = ((a.current + 50) / 50).clamp(0, 1)),
        );
    _watch.start();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_watch.elapsed.inSeconds >= _max) _stop();
      setState(() {});
    });
    setState(() => _path = path);
  }

  Future<void> _stop() async {
    _tick?.cancel();
    _amp?.cancel();
    _watch.stop();
    await _rec.stop();
    if (!mounted) return;
    if (_watch.elapsed.inSeconds < _min) {
      final f = File(_path!);
      if (await f.exists()) await f.delete();
      _watch.reset();
      setState(() {
        _path = null;
        _error = t(widget.text == null ? 'sample_too_short' : 'read_too_short');
      });
      return;
    }
    Navigator.pop(context, _path);
  }

  Future<void> _cancel() async {
    if (_path != null) {
      await _rec.stop();
      final f = File(_path!);
      if (await f.exists()) await f.delete();
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recording = _path != null;
    final secs = _watch.elapsed.inSeconds;
    return AlertDialog(
      title: Text(t(widget.text == null ? 'record_sample' : 'read_now')),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.text == null) ...[
            Text(t('sample_read_hint'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final (code, label) in [
                  for (final l in appLanguages)
                    if (voiceScripts.containsKey(l.code)) (l.code, l.native),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _lang == code,
                    onSelected: recording
                        ? null
                        : (_) => setState(() {
                            _lang = code;
                            _idx = 0;
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Container(
            key: const ValueKey('sample_passage'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              widget.text ?? voiceScripts[_lang]![_idx],
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          ),
          if (widget.text == null)
            Row(
              children: [
                Text(
                  '${_idx + 1}/${voiceScripts[_lang]!.length}',
                  style: theme.textTheme.bodySmall,
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => setState(
                    () => _idx = (_idx + 1) % voiceScripts[_lang]!.length,
                  ),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(t('sample_next')),
                ),
              ],
            ),
          InkWell(
            onTap: () => setState(() => _tips = !_tips),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.lightbulb_outline,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      t('sample_tips_title'),
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  Icon(_tips ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (_tips)
            DefaultTextStyle.merge(
              style: theme.textTheme.bodySmall,
              child: Column(
                children: [
                  for (final line in t('sample_tips').split('\n')) Bullet(line),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (recording) ...[
            LinearProgressIndicator(value: secs / 15 > 1 ? 1 : secs / 15),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.fiber_manual_record,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Text('0:${secs.toString().padLeft(2, '0')}'),
                const SizedBox(width: 12),
                Expanded(
                  child: LinearProgressIndicator(
                    value: _level,
                    minHeight: 4,
                    color: Brand.gold,
                  ),
                ),
              ],
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_error == t('mic_denied_settings'))
            TextButton.icon(
              onPressed: MicPlatform.openAppSettings,
              icon: const Icon(Icons.settings),
              label: Text(t('open_app_settings')),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: _cancel, child: Text(t('cancel'))),
        if (!recording)
          FilledButton.icon(
            onPressed: _start,
            icon: const Icon(Icons.mic),
            label: Text(t('sample_start')),
          )
        else
          FilledButton.icon(
            onPressed: secs >= _min ? _stop : null,
            icon: const Icon(Icons.stop),
            label: Text(t('sample_stop')),
          ),
      ],
    );
  }
}
