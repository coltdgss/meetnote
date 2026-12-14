import 'package:material_ui/material_ui.dart';

import '../langs.dart';
import '../models.dart';
import '../native.dart';
import '../packs.dart';

/// Shows which languages the phone already transcribes by itself, and the
/// app's own packs for the rest. Nothing is downloaded without a tap.
class PacksScreen extends StatefulWidget {
  const PacksScreen({super.key});
  @override
  State<PacksScreen> createState() => _PacksScreenState();
}

class _PacksScreenState extends State<PacksScreen> {
  OsSpeech? _os;
  final Map<String, double> _progress = {};
  final Set<String> _cancel = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final os = await Native.osSpeech();
    if (mounted) setState(() => _os = os);
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _install(Pack p) async {
    final free = await Native.freeBytes(Packs.root());
    if (free >= 0 && free < p.bytes * 3) {
      _snack('Cần khoảng ${sizeLabel(p.bytes * 3)} trống để tải và giải nén gói này.');
      return;
    }
    setState(() => _progress[p.id] = 0);
    try {
      await Packs.install(
        p,
        onProgress: (v) {
          if (mounted) setState(() => _progress[p.id] = v);
        },
        cancelled: () => _cancel.contains(p.id),
      );
      _snack('Đã cài ${p.title}.');
    } catch (e) {
      if (!isCancel(e)) _snack('Không tải được ${p.title}: $e');
    } finally {
      _cancel.remove(p.id);
      if (mounted) setState(() => _progress.remove(p.id));
    }
  }

  Future<void> _remove(Pack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Xoá gói ${p.title}?'),
        content: Text(
          'Giải phóng ${sizeLabel(Packs.sizeOnDisk(p))}. Các lời chép đã có '
          'không bị ảnh hưởng. Có thể tải lại bất cứ lúc nào.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá gói')),
        ],
      ),
    );
    if (ok != true) return;
    await Packs.remove(p);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final os = _os;
    return Scaffold(
      appBar: AppBar(title: const Text('Ngôn ngữ chép lời')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _Header('Bộ chép lời có sẵn của điện thoại (dùng trước tiên)'),
          if (os == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            )
          else if (!os.available)
            const ListTile(
              title: Text('Điện thoại này chưa cho ứng dụng dùng bộ chép lời trên máy.'),
              subtitle: Text(
                'Cần Android 13 trở lên có dịch vụ nhận dạng giọng nói của Google. '
                'Vẫn dùng được các gói của ứng dụng ở trên.',
              ),
            )
          else
            for (final l in langs) _osTile(os, l),
          const _Header('Gói của ứng dụng (khi điện thoại không có ngôn ngữ đó)'),
          for (final p in allPacks) _packTile(p),
        ],
      ),
    );
  }

  Widget _packTile(Pack p) {
    final busy = _progress[p.id];
    final installed = Packs.installed(p);
    return ListTile(
      title: Text(p.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.about}\n${sizeLabel(p.bytes)} · ${p.license}'),
          if (busy != null) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(value: busy > 0 ? busy : null),
          ],
        ],
      ),
      isThreeLine: true,
      trailing: busy != null
          ? IconButton(
              tooltip: 'Huỷ tải',
              icon: const Icon(Icons.close),
              onPressed: () => _cancel.add(p.id),
            )
          : installed
              ? IconButton(
                  tooltip: 'Xoá gói',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(p),
                )
              : IconButton(
                  tooltip: 'Tải gói',
                  icon: const Icon(Icons.download),
                  onPressed: () => _install(p),
                ),
    );
  }

  Widget _osTile(OsSpeech os, Lang l) {
    final has = os.has(l.locale);
    final can = os.canDownload(l.locale);
    final pending = os.pending.any(
      (x) => x.toLowerCase().startsWith(l.locale.split('-').first.toLowerCase()),
    );
    return ListTile(
      dense: true,
      title: Text(l.name),
      subtitle: Text(
        has
            ? 'Đã có trên máy'
            : pending
                ? 'Điện thoại đang tải'
                : can
                    ? 'Điện thoại tải được'
                    : 'Điện thoại không hỗ trợ, dùng gói của ứng dụng',
      ),
      trailing: !has && can && !pending
          ? TextButton(
              onPressed: () async {
                final ok = await Native.osDownload(l.locale);
                _snack(ok ? 'Đã nhờ điện thoại tải ${l.name}.' : 'Không tải được.');
                await _load();
              },
              child: const Text('Tải'),
            )
          : has
              ? const Icon(Icons.check_circle_outline)
              : null,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}
