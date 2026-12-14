import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../langs.dart';
import '../legal.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';
import '../recorder.dart';
import '../settings.dart';
import '../store.dart';
import '../transcriber.dart';
import 'meeting.dart';

/// Below this much free space we warn before recording.
const _warnFreeBytes = 500 * 1024 * 1024;

class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key});
  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final _name = TextEditingController();
  final _project = TextEditingController();
  String _lang = 'vi';
  Meeting? _meeting;
  LiteRecorder? _rec;
  bool _busy = false;
  int _free = -1;
  OsSpeech? _os;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    // Read before the first build: the language dropdown only takes its
    // initial value once.
    final last = Settings.meetingLanguage;
    _lang = last.isEmpty ? 'vi' : last;
    _project.text = Settings.lastProject;
    _prepare();
  }

  Future<void> _prepare() async {
    _free = await Native.freeBytes(Store.i.root);
    if (mounted) setState(() {});
    _os = await Native.osSpeech();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _rec?.dispose();
    _name.dispose();
    _project.dispose();
    super.dispose();
  }

  bool get _recording => _rec != null;

  Future<void> _askBattery() async {
    if (await FlutterForegroundTask.isIgnoringBatteryOptimizations) return;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('record.battery_title')),
        content: Text(t('record.battery_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('record.later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('record.open_settings')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_free >= 0 && _free < LiteRecorder.minFreeBytes) {
        _snack(t('record.no_space', {'size': sizeLabel(_free)}));
        return;
      }
      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      await _askBattery();
      final m = await Store.i.create(
        name: _name.text.trim(),
        project: _project.text.trim(),
        language: _lang,
      );
      final rec = LiteRecorder('${m.folder}/audio');
      if (!await rec.hasPermission()) {
        await Store.i.deleteMeetingFolder(m);
        _snack(t('record.need_mic'));
        return;
      }
      await Settings.setMeetingLanguage(_lang);
      await Settings.setLastProject(_project.text.trim());
      await KeepAwake.start(t('record.recording'), mic: true);
      await rec.start();
      rec.stoppedReason.addListener(() {
        final r = rec.stoppedReason.value;
        if (r != null) {
          _snack(r);
          _finish();
        }
      });
      setState(() {
        _meeting = m;
        _rec = rec;
      });
    } catch (e) {
      _snack(t('record.start_failed', {'e': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePause() async {
    final r = _rec;
    if (r == null) return;
    if (r.paused) {
      await r.resume();
    } else {
      await r.pause();
    }
    setState(() {});
  }

  Future<void> _finish() async {
    final r = _rec;
    final m = _meeting;
    if (r == null || m == null || _busy) return;
    setState(() => _busy = true);
    final secs = await r.stop();
    await KeepAwake.stop();
    m.durationSec = secs;
    await Store.i.save(m);
    // The folder name carries the duration, so rename once it is known.
    await Store.i.rename(m);
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => MeetingScreen(meeting: m, offerTranscribe: true),
      ),
    );
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _snack(t('record.stop_first'));
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_recording ? t('record.recording') : t('record.new')),
        ),
        body: _recording ? _recordingView() : _form(),
      ),
    );
  }

  Widget _form() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_free >= 0 && _free < _warnFreeBytes)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(t('record.low_space', {'size': sizeLabel(_free)})),
            ),
          ),
        TextField(
          controller: _name,
          decoration: InputDecoration(labelText: t('record.name_label')),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _project,
          decoration: InputDecoration(labelText: t('record.project_label')),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _lang,
          decoration: InputDecoration(labelText: t('record.language_label')),
          items: [
            for (final l in langs)
              DropdownMenuItem(value: l.code, child: Text(l.name)),
          ],
          onChanged: (v) => setState(() {
            _lang = v ?? 'vi';
            _asked = false;
          }),
        ),
        const SizedBox(height: 8),
        _langStatus(),
        const SizedBox(height: 16),
        if (Settings.consentReminder) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.record_voice_over),
                  const SizedBox(width: 12),
                  Expanded(child: Text(noticeRecordingConsent)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          onPressed: _busy ? null : _start,
          icon: const Icon(Icons.mic),
          label: Text(t('record.start')),
        ),
        const SizedBox(height: 16),
        Text(t('record.chunks_note')),
      ],
    );
  }

  /// Whether the phone itself can transcribe the chosen language: if not,
  /// offer to have the phone download it first; the app's own pack is the
  /// last resort.
  Widget _langStatus() {
    final os = _os;
    final l = langOf(_lang);
    if (os == null) return const SizedBox.shrink();
    final small = Theme.of(context).textTheme.bodySmall;
    if (os.has(l.locale)) {
      return Text(t('record.os_has', {'lang': l.name}), style: small);
    }
    final pending = os.pending.any(
      (x) => x.toLowerCase().startsWith(l.locale.split('-').first.toLowerCase()),
    );
    if (pending || _asked) {
      return Text(t('record.os_pending', {'lang': l.name}), style: small);
    }
    if (os.canDownload(l.locale)) {
      return Row(
        children: [
          Expanded(
            child: Text(t('record.os_can', {'lang': l.name}), style: small),
          ),
          TextButton(
            onPressed: () async {
              final r = await Native.osDownload(l.locale);
              setState(() => _asked = r);
              if (!r) _snack(t('record.os_failed', {'lang': l.name}));
            },
            child: Text(t('record.ask_download')),
          ),
        ],
      );
    }
    final p = suggestPack(_lang);
    final has = p != null && Packs.installed(p);
    return Text(
      has
          ? t('record.use_pack', {'lang': l.name, 'pack': p.title})
          : p == null
              ? t('record.no_engine', {'lang': l.name})
              : t('record.pack_later', {
                  'lang': l.name,
                  'pack': p.title,
                  'size': sizeLabel(p.bytes),
                }),
      style: small,
    );
  }

  Widget _recordingView() {
    final r = _rec!;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<double>(
            valueListenable: r.elapsed,
            builder: (_, v, _) => Text(
              clock(v),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.displayMedium,
            ),
          ),
          const SizedBox(height: 24),
          ValueListenableBuilder<double>(
            valueListenable: r.level,
            builder: (_, v, _) => LinearProgressIndicator(
              value: r.paused ? 0 : v,
              minHeight: 10,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            r.paused
                ? t('record.paused')
                : t('record.recording_lang', {'lang': langOf(_lang).name}),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _togglePause,
                icon: Icon(r.paused ? Icons.play_arrow : Icons.pause),
                label: Text(r.paused ? t('record.resume') : t('record.pause')),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _finish,
                icon: const Icon(Icons.stop),
                label: Text(t('record.stop_save')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
