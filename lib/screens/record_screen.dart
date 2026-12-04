import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/pipeline.dart';
import '../services/recorder.dart';
import '../settings.dart';
import '../storage.dart';
import 'widgets.dart';

/// Records a meeting. Pops with the new meeting id once stopped.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key});

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final _rec = MeetingRecorder();
  Meeting? _meeting;
  bool _paused = false;
  bool _stopping = false;
  String? _error;
  final _watch = Stopwatch();
  Timer? _ticker;
  StreamSubscription? _ampSub;
  final List<double> _levels = List.filled(48, 0);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (!await _rec.ensurePermissions()) {
      setState(() => _error = t('mic_denied'));
      return;
    }
    final store = MeetingStore.instance;
    final now = DateTime.now();
    final m = Meeting(
      id: store.newId(),
      title: '# ${t('meetings')} ${fmtDate(now)}',
      createdAt: now,
      audioFile: 'audio.m4a',
    );
    await _rec.start(await store.audioPath(m),
        title: t('recording'), text: t('notif_text'));
    _meeting = m;
    _watch.start();
    _ticker = Timer.periodic(
        const Duration(milliseconds: 500), (_) => setState(() {}));
    _ampSub = _rec.amplitude().listen((a) {
      // dBFS (-160..0) to 0..1
      final v = ((a.current + 50) / 50).clamp(0.0, 1.0);
      setState(() {
        _levels.removeAt(0);
        _levels.add(v);
      });
    });
    setState(() {});
  }

  Future<void> _togglePause() async {
    if (_paused) {
      await _rec.resume();
      _watch.start();
    } else {
      await _rec.pause();
      _watch.stop();
    }
    setState(() => _paused = !_paused);
  }

  Future<void> _stop() async {
    final m = _meeting;
    if (m == null || _stopping) return;
    setState(() => _stopping = true);
    _watch.stop();
    await _rec.stop();
    m.durationSec = _watch.elapsed.inSeconds;
    await MeetingStore.instance.save(m);
    if (Settings.instance.autoProcess) Pipeline.instance.process(m.id);
    if (mounted) Navigator.of(context).pop(m.id);
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('discard_confirm')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false), child: Text(t('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: Text(t('discard'))),
        ],
      ),
    );
    if (ok != true) return;
    await _rec.cancel();
    if (_meeting != null) await MeetingStore.instance.delete(_meeting!.id);
    _meeting = null;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ampSub?.cancel();
    _rec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      // Leaving must go through Stop or Discard so nothing is lost by accident.
      canPop: _meeting == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _discard();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_paused ? t('paused') : t('recording'))),
        body: _error != null
            ? Center(child: Text(_error!))
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  const Spacer(),
                  Text(fmtTime(_watch.elapsed.inSeconds),
                      style: Theme.of(context)
                          .textTheme
                          .displayLarge
                          ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 80,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: _levels
                          .map((v) => Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 1),
                                  height: math.max(3, v * 80),
                                  decoration: BoxDecoration(
                                    color: _paused ? scheme.outline : scheme.primary,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(t('keep_screen'),
                      style: Theme.of(context).textTheme.bodySmall),
                  const Spacer(),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    IconButton.outlined(
                      iconSize: 32,
                      tooltip: t('discard'),
                      onPressed: _meeting == null ? null : _discard,
                      icon: const Icon(Icons.delete_outline),
                    ),
                    IconButton.filled(
                      iconSize: 48,
                      tooltip: _paused ? t('resume') : t('pause'),
                      onPressed: _meeting == null ? null : _togglePause,
                      icon: Icon(_paused ? Icons.mic : Icons.pause),
                    ),
                    IconButton.filledTonal(
                      iconSize: 32,
                      tooltip: t('stop_and_process'),
                      onPressed: _meeting == null || _stopping ? null : _stop,
                      icon: const Icon(Icons.stop),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(t('stop_and_process'),
                      style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 24),
                ]),
              ),
      ),
    );
  }
}
