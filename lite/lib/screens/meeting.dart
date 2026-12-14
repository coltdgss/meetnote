import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../export.dart';
import '../langs.dart';
import '../legal.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';
import '../prompts.dart';
import '../store.dart';
import '../transcriber.dart';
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
      _snack('Đang chép lời một cuộc họp khác, vui lòng chờ.');
      return;
    }
    if (Store.i.audioParts(m).isEmpty) {
      _snack('Cuộc họp này không còn file ghi âm.');
      return;
    }
    final os = await Native.osSpeech();
    final engines = enginesFor(m.language, os);
    if (!mounted) return;
    final lang = langOf(m.language);
    final engine = await showModalBottomSheet<Engine>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text('Chép lời ${lang.name}'),
              subtitle: const Text('Chạy ngay trên điện thoại, không cần mạng.'),
            ),
            for (final e in engines)
              ListTile(
                leading: Icon(e == Engine.os ? Icons.phone_android : Icons.memory),
                title: Text(engineLabel(e)),
                subtitle: e == engines.first ? const Text('Nên dùng') : null,
                onTap: () => Navigator.pop(c, e),
              ),
            if (engines.isEmpty)
              const ListTile(
                title: Text('Chưa có bộ chép lời cho ngôn ngữ này.'),
              ),
            if (!os.has(lang.locale) && os.canDownload(lang.locale))
              ListTile(
                leading: const Icon(Icons.download),
                title: Text('Tải ${lang.name} cho điện thoại'),
                subtitle: const Text('Do điện thoại tải, không tốn dung lượng ứng dụng.'),
                onTap: () async {
                  Navigator.pop(c);
                  final ok = await Native.osDownload(lang.locale);
                  _snack(ok
                      ? 'Điện thoại đang tải ${lang.name}. Xong thì bấm Chép lời lại.'
                      : 'Điện thoại không tải được ${lang.name}.');
                },
              ),
            if (engines.where((e) => e != Engine.os).isEmpty &&
                suggestPack(m.language) != null)
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: Text('Tải gói ${suggestPack(m.language)!.title}'),
                subtitle: Text(
                  '${sizeLabel(suggestPack(m.language)!.bytes)}, dùng khi điện thoại không có ngôn ngữ này.',
                ),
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
                title: const Text('Muốn tách theo người nói?'),
                subtitle: Text(
                  'Tải gói Phân biệt người nói (${sizeLabel(packSpeaker.bytes)}).',
                ),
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
    if (engine == null) return;
    if (_segs.isNotEmpty && mounted) {
      final ok = await _confirm(
        'Chép lời lại?',
        'Bản hiện tại được giữ lại thành bản gốc cũ, không bị mất.',
        'Chép lại',
      );
      if (!ok) return;
    }
    TranscribeJob.start(m, engine).catchError((Object e) {
      _snack('Chép lời lỗi: $e');
    });
    setState(() {});
  }

  // ---------- editing ----------

  Future<void> _editSegment(int i) async {
    final ctl = TextEditingController(text: _segs[i].text);
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Sửa đoạn ${clock(_segs[i].start)}'),
        content: TextField(controller: ctl, maxLines: null, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctl.text),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (text == null || text == _segs[i].text) return;
    setState(() => _segs[i].text = text);
    await Store.i.saveTranscript(m, _segs);
  }

  Future<void> _renameSpeakers() async {
    final ids = {for (final s in _segs) s.speaker}..remove(0);
    if (ids.isEmpty) {
      _snack('Bản chép lời này chưa tách người nói.');
      return;
    }
    final ctls = {
      for (final id in ids.toList()..sort())
        id: TextEditingController(text: m.speakerNames[id] ?? ''),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Đặt tên người nói'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in ctls.entries)
                TextField(
                  controller: e.value,
                  decoration: InputDecoration(labelText: 'Người ${e.key}'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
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
        title: const Text('Đổi tên cuộc họp'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Tên')),
            TextField(controller: project, decoration: const InputDecoration(labelText: 'Dự án')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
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

  Future<void> _restoreOriginal() async {
    final ok = await _confirm(
      'Quay về bản chép lời gốc?',
      'Các chỗ đã sửa tay sẽ bị bỏ, quay về đúng bản máy chép ra lần gần nhất.',
      'Quay về',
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
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return r == true;
  }

  // ---------- sharing ----------

  Future<void> _export(ExportFormat f) async {
    if (_segs.isEmpty) {
      _snack('Chưa có lời chép để xuất.');
      return;
    }
    try {
      final path = await exportFile(m, _segs, f);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], subject: m.name),
      );
    } catch (e) {
      _snack('Không xuất được ${formatLabel(f)}: $e');
    }
  }

  Future<void> _sendToAi() async {
    if (_segs.isEmpty) {
      _snack('Chưa có lời chép để gửi.');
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
      appBar: AppBar(
        title: Text(m.name.isEmpty ? 'Cuộc họp' : m.name),
        actions: [
          IconButton(
            tooltip: 'Gửi cho AI',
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
                default:
                  final f = ExportFormat.values.byName(v);
                  await _export(f);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'transcribe', child: Text('Chép lời (lại)')),
              const PopupMenuItem(value: 'speakers', child: Text('Đặt tên người nói')),
              const PopupMenuItem(value: 'rename', child: Text('Đổi tên, dự án')),
              if (Store.i.hasOriginal(m))
                const PopupMenuItem(value: 'original', child: Text('Quay về bản gốc')),
              const PopupMenuDivider(),
              for (final f in ExportFormat.values)
                PopupMenuItem(value: f.name, child: Text('Xuất ${formatLabel(f)}')),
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
      langOf(m.language).name,
      if (m.project.isNotEmpty) m.project,
      if (m.engine.isNotEmpty) m.engine,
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
                  builder: (_, v, _) => Text('Đang chép lời · $v'),
                ),
              ),
              TextButton(onPressed: job.cancel, child: const Text('Dừng')),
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
                    ? 'Lời chép sẽ hiện ở đây khi xong.'
                    : m.status == 'failed'
                        ? 'Lần chép lời trước bị lỗi. Có thể thử lại.'
                        : 'Chưa chép lời cuộc họp này.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (!working)
                FilledButton.icon(
                  onPressed: _transcribe,
                  icon: const Icon(Icons.subtitles),
                  label: const Text('Chép lời'),
                ),
            ],
          ),
        ),
      );
    }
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
        return InkWell(
          onTap: () => _editSegment(i),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [clock(s.start), if (who.isNotEmpty) who].join(' · '),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                    ),
              ),
              const SizedBox(height: 2),
              SelectableText(s.text),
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
    final t = widget.templates;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gửi cho AI của bạn', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            const Text(
              'Ứng dụng không tự chạy AI. Lời chép (có giờ và người nói) được '
              'gửi kèm câu lệnh dưới đây sang ứng dụng AI bạn chọn. '
              'Câu lệnh cũng được chép sẵn để dán nếu ứng dụng không tự điền.',
            ),
            const SizedBox(height: 8),
            Text(
              noticeSendOut,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (i, p) in t.indexed)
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
                  label: const Text('Sửa mẫu'),
                  onPressed: widget.onEditTemplates,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _prompt,
              maxLines: 5,
              minLines: 3,
              decoration: const InputDecoration(
                labelText: 'Câu lệnh gửi kèm',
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
                  label: Text('Mở ${aiAppNames[pkg] ?? pkg}'),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                await _shareAny();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.share),
              label: const Text('Ứng dụng khác (Zalo, email, Drive…)'),
            ),
          ],
        ),
      ),
    );
  }
}
