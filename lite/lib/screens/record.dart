import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../langs.dart';
import '../models.dart';
import '../native.dart';
import '../recorder.dart';
import '../store.dart';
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

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final p = await SharedPreferences.getInstance();
    _lang = p.getString('last_lang') ?? 'vi';
    _project.text = p.getString('last_project') ?? '';
    _free = await Native.freeBytes(Store.i.root);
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
        title: const Text('Giữ ghi âm khi tắt màn hình?'),
        content: const Text(
          'Một số điện thoại tự tắt ứng dụng chạy nền để tiết kiệm pin, '
          'làm mất đoạn ghi âm. Cho MeetNote Lite được bỏ qua chế độ '
          'tiết kiệm pin để ghi các cuộc họp dài an toàn hơn.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Mở cài đặt'),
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
        _snack('Điện thoại còn ${sizeLabel(_free)}, không đủ để ghi âm. '
            'Hãy dọn bớt dung lượng trước.');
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
        _snack('Cần quyền micro để ghi âm.');
        return;
      }
      final p = await SharedPreferences.getInstance();
      await p.setString('last_lang', _lang);
      await p.setString('last_project', _project.text.trim());
      await KeepAwake.start('Đang ghi âm', mic: true);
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
      _snack('Không bắt đầu ghi được: $e');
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
        if (!didPop) _snack('Bấm Dừng để lưu cuộc họp trước khi thoát.');
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_recording ? 'Đang ghi âm' : 'Ghi âm mới')),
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
              child: Text(
                'Điện thoại chỉ còn ${sizeLabel(_free)}. Một giờ ghi âm '
                'cần khoảng 115 MB. Có thể dọn bớt trong mục Dung lượng.',
              ),
            ),
          ),
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'Tên cuộc họp (không bắt buộc)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _project,
          decoration: const InputDecoration(
            labelText: 'Dự án (không bắt buộc)',
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _lang,
          decoration: const InputDecoration(labelText: 'Ngôn ngữ chính'),
          items: [
            for (final l in langs)
              DropdownMenuItem(value: l.code, child: Text(l.name)),
          ],
          onChanged: (v) => setState(() => _lang = v ?? 'vi'),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _busy ? null : _start,
          icon: const Icon(Icons.mic),
          label: const Text('Bắt đầu ghi'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Âm thanh được lưu thành từng đoạn 5 phút, nên nếu điện thoại '
          'tắt đột ngột thì chỉ mất vài giây cuối. Chép lời làm sau khi '
          'ghi xong, ngay trên máy.',
        ),
      ],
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
            r.paused ? 'Đã tạm dừng' : 'Đang ghi · ${langOf(_lang).name}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _togglePause,
                icon: Icon(r.paused ? Icons.play_arrow : Icons.pause),
                label: Text(r.paused ? 'Ghi tiếp' : 'Tạm dừng'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _finish,
                icon: const Icon(Icons.stop),
                label: const Text('Dừng và lưu'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
