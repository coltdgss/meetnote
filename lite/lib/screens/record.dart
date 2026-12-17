import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart' show InputDevice, InputDeviceType;

import '../audio_setup.dart';
import '../i18n.dart';
import '../langs.dart';
import '../live_text.dart';
import '../widgets/lang_picker.dart';
import '../legal.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';
import '../recorder.dart';
import '../recording_now.dart';
import '../drive_backup.dart';
import '../settings.dart';
import '../stats.dart';
import '../setup.dart';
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
  LiveCaptions? _live;
  bool _busy = false;
  int _free = -1;
  OsSpeech? _os;
  bool _asked = false;
  InputDevice? _mic;
  bool _tips = Settings.recordTips;
  MicMode _mode = Settings.micMode == 'far' ? MicMode.far : MicMode.near;

  /// Languages the one-tap chips and the in-meeting button go through.
  late final List<String> _quick = SetupStatus.myLanguages();

  /// Language being spoken now, changed with the big button while recording.
  String _now = 'vi';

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
    _mic = await LiteRecorder.externalMic();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_meeting != null && recordingNow.value == _meeting!.id) recordingNow.value = null;
    _live?.stop();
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
        micMode: _mode.name,
        cleanAudio: Settings.cleanAudio,
      );
      recordingNow.value = m.id;
      final rec = LiteRecorder('${m.folder}/audio', mode: _mode);
      if (!await rec.hasPermission()) {
        recordingNow.value = null;
        await Store.i.deleteMeetingFolder(m);
        _snack(t('record.need_mic'));
        return;
      }
      await Settings.setMeetingLanguage(_lang);
      await Settings.setLastProject(_project.text.trim());
      await KeepAwake.start(t('record.recording'), mic: true);
      await rec.start();
      final src = rec.usedSource;
      if (src != null) {
        m.micSource = AndroidSource.name(src);
        await Store.i.save(m);
      }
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
        _now = _lang;
      });
      if (LiveCaptions.enabled) await _startLive();
    } catch (e) {
      _snack(t('record.start_failed', {'e': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startLive() async {
    final r = _rec;
    final m = _meeting;
    if (r == null || m == null) return;
    final live = LiveCaptions(m, r.audioDir, gapCount: r.gapCount);
    setState(() => _live = live);
    await live.start();
  }

  /// Turns words-while-recording on or off for this and later meetings.
  Future<void> _toggleLive() async {
    final on = _live == null;
    await Settings.setLiveText(on);
    if (on) {
      await _startLive();
    } else {
      await _live?.stop();
      setState(() => _live = null);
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
    await _live?.stop();
    final secs = await r.stop();
    await KeepAwake.stop();
    m.durationSec = secs;
    await Store.i.save(m);
    // The folder name carries the duration, so rename once it is known.
    await Store.i.rename(m);
    recordingNow.value = null;
    Backup.i.run();
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => MeetingScreen(meeting: m, offerTranscribe: true),
      ),
    );
  }

  Future<String?> _pickLanguage() => pickMeetingLanguage(
        context,
        selected: _recording ? _now : _lang,
        top: _quick,
        os: _os,
      );

  /// The languages the big button goes round, the starting one included.
  List<String> get _cycle => [
        ..._quick,
        if (!_quick.contains(_lang)) _lang,
      ];

  Future<void> _switchTo(String lang) async {
    final r = _rec;
    final m = _meeting;
    if (r == null || m == null || lang == _now) return;
    m.switchLanguage(r.elapsed.value, lang);
    setState(() => _now = lang);
    await Stats.add(StatKey.langSwitches, lang: lang);
    await Store.i.save(m);
    await KeepAwake.update(
      t('record.recording_lang', {'lang': langOf(lang).name}),
    );
  }

  Future<void> _nextLanguage() async {
    final c = _cycle;
    if (c.length < 2) {
      final v = await _pickLanguage();
      if (v != null) await _switchTo(v);
      return;
    }
    await _switchTo(c[(c.indexOf(_now) + 1) % c.length]);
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
        Text(t('record.language_label'), style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final code in {..._quick, _lang})
              ChoiceChip(
                label: Text(langOf(code).name),
                selected: code == _lang,
                onSelected: (_) => setState(() {
                  _lang = code;
                  _asked = false;
                }),
              ),
            ActionChip(
              avatar: const Icon(Icons.more_horiz, size: 18),
              label: Text(t('record.other_lang')),
              onPressed: () async {
                final v = await _pickLanguage();
                if (v != null) {
                  setState(() {
                    _lang = v;
                    _asked = false;
                  });
                }
              },
            ),
          ],
        ),
        if (_quick.length > 1) ...[
          const SizedBox(height: 4),
          Text(
            t('record.switch_hint', {
              'langs': _quick.map((l) => langOf(l).name).join(' → '),
            }),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        _langStatus(),
        const SizedBox(height: 12),
        _modePicker(),
        const SizedBox(height: 12),
        _micLine(_mic),
        if (suggestExternalMic(DeviceAudio.current, _mode, external: _mic != null)) ...[
          const SizedBox(height: 8),
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.mic_external_on),
                  const SizedBox(width: 12),
                  Expanded(child: Text(t('mic.external_hint'))),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_tips) ...[_tipsCard(), const SizedBox(height: 16)],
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
          const SizedBox(height: 8),
          ValueListenableBuilder<AudioQuality>(
            valueListenable: r.quality,
            builder: (_, q, _) => _qualityLine(r.paused ? AudioQuality.ok : q),
          ),
          ValueListenableBuilder<InputDevice?>(
            valueListenable: r.mic,
            builder: (_, d, _) => _micLine(d, center: true),
          ),
          Text(
            t('mic.mode_now', {'mode': t('mic.${_mode.name}')}),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ValueListenableBuilder<int>(
            valueListenable: r.gapCount,
            builder: (_, n, _) => n == 0
                ? const SizedBox.shrink()
                : Text(
                    t('record.gaps', {'n': n}),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
          ),
          const SizedBox(height: 12),
          if (r.paused)
            Text(t('record.paused'), textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Expanded(child: _livePanel()),
          const SizedBox(height: 12),
          _langButton(),
          const SizedBox(height: 24),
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

  /// What is being said, as a preview, with a switch to turn it off.
  Widget _livePanel() {
    final live = _live;
    final toggle = Align(
      alignment: AlignmentDirectional.centerEnd,
      child: TextButton.icon(
        onPressed: _toggleLive,
        icon: Icon(live == null ? Icons.subtitles_outlined : Icons.subtitles_off_outlined),
        label: Text(live == null ? t('live.turn_on') : t('live.turn_off')),
      ),
    );
    return LayoutBuilder(builder: (context, c) {
      // Small screens leave little room: one line and the switch.
      if (c.maxHeight < 150) {
        return SingleChildScrollView(
          child: live == null
              ? toggle
              : Card(
                  margin: EdgeInsets.zero,
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Expanded(
                        child: ValueListenableBuilder<List<LiveLine>>(
                          valueListenable: live.lines,
                          builder: (_, lines, _) => Text(
                            lines.isEmpty ? t('live.title') : lines.last.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textDirection: lines.isEmpty ? null : textDirOf(lines.last.text),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: t('live.turn_off'),
                        onPressed: _toggleLive,
                        icon: const Icon(Icons.subtitles_off_outlined),
                      ),
                    ],
                  ),
                ),
        );
      }
      if (live == null) return Column(children: [const Spacer(), toggle]);
      return _liveCard(live, toggle);
    });
  }

  Widget _liveCard(LiveCaptions live, Widget toggle) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('live.title'), style: theme.textTheme.labelMedium),
            Expanded(
              child: ValueListenableBuilder<List<LiveLine>>(
                valueListenable: live.lines,
                builder: (_, lines, _) => ListView(
                  reverse: true,
                  children: [
                    for (final l in lines.reversed.take(40))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(l.text, textDirection: textDirOf(l.text)),
                      ),
                  ],
                ),
              ),
            ),
            ValueListenableBuilder<LiveState>(
              valueListenable: live.state,
              builder: (_, st, _) {
                final note = switch (st) {
                  LiveState.noPack => t('live.no_pack', {'lang': langOf(_now).name}),
                  LiveState.tooSlow => t('live.too_slow'),
                  LiveState.stoppedForRecording => t('live.stopped_gap'),
                  LiveState.failed => t('live.failed'),
                  _ => '',
                };
                return note.isEmpty
                    ? const SizedBox.shrink()
                    : Text(note, style: theme.textTheme.bodySmall);
              },
            ),
            toggle,
          ],
        ),
      ),
    );
  }

  /// Close by, or a meeting room: picks how the phone listens.
  Widget _modePicker() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('mic.mode_title'), style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          SegmentedButton<MicMode>(
            segments: [
              for (final mode in MicMode.values)
                ButtonSegment(
                  value: mode,
                  icon: Icon(mode == MicMode.near ? Icons.person : Icons.groups),
                  label: Text(t('mic.${mode.name}')),
                ),
            ],
            selected: {_mode},
            onSelectionChanged: (v) async {
              setState(() => _mode = v.first);
              await Settings.setMicMode(v.first.name);
            },
          ),
          const SizedBox(height: 4),
          Text(
            t('mic.${_mode.name}_hint'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (DeviceAudio.current.tier == DeviceTier.low)
            Text(
              t('mic.device_low_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );

  static String micName(InputDevice? d) {
    if (d == null) return t('record.mic_phone');
    final kind = switch (d.type) {
      InputDeviceType.wiredHeadset || InputDeviceType.lineIn =>
        t('record.mic_wired'),
      InputDeviceType.usb => t('record.mic_usb'),
      _ => t('record.mic_bluetooth'),
    };
    return d.label.trim().isEmpty ? kind : '$kind (${d.label.trim()})';
  }

  Widget _micLine(InputDevice? d, {bool center = false}) => Row(
        mainAxisAlignment:
            center ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Icon(d == null ? Icons.smartphone : Icons.headset_mic, size: 18),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              t('record.mic_now', {'mic': micName(d)}),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );

  Widget _qualityLine(AudioQuality q) {
    final cs = Theme.of(context).colorScheme;
    final (icon, text, color) = switch (q) {
      AudioQuality.ok => (Icons.check_circle_outline, t('record.sound_ok'), cs.primary),
      AudioQuality.quiet => (Icons.volume_down, t('record.sound_quiet'), cs.error),
      AudioQuality.clipping => (Icons.warning_amber, t('record.sound_clipping'), cs.error),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: color),
          ),
        ),
      ],
    );
  }

  Widget _tipsCard() => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.tips_and_updates_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      t('record.tips_title'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final k in ['near', 'mic', 'quiet', 'one', 'words'])
                Padding(
                  padding: const EdgeInsets.only(left: 36, right: 8, bottom: 4),
                  child: Text('• ${t('record.tip_$k')}'),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    await Settings.setRecordTips(false);
                    setState(() => _tips = false);
                    _snack(t('record.tips_hidden'));
                  },
                  child: Text(t('record.tips_hide')),
                ),
              ),
            ],
          ),
        ),
      );

  /// One big button: shows the language being spoken and moves to the next
  /// of the user's languages; a long press opens the full list.
  Widget _langButton() {
    final m = _meeting;
    final cs = Theme.of(context).colorScheme;
    final c = _cycle;
    final next = c.length < 2 ? null : c[(c.indexOf(_now) + 1) % c.length];
    return Column(
      children: [
        SizedBox(
          height: 96,
          width: double.infinity,
          child: FilledButton.tonal(
            onPressed: _nextLanguage,
            onLongPress: () async {
              final v = await _pickLanguage();
              if (v != null) await _switchTo(v);
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _now.toUpperCase(),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                ),
                Text(langOf(_now).name),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          next == null
              ? t('record.switch_pick')
              : t('record.switch_next', {'lang': langOf(next).name}),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (m != null && m.langSwitches.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            m.langSwitches
                .map((s) => '${clock(s.at)} → ${s.lang.toUpperCase()}')
                .join('   '),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
