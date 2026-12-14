import 'package:material_ui/material_ui.dart';

import '../langs.dart';
import '../models.dart';
import '../store.dart';
import '../transcriber.dart';
import 'legal_screens.dart';
import 'meeting.dart';
import 'packs_screen.dart';
import 'record.dart';
import 'storage_screen.dart';
import 'templates_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Meeting> _meetings = [];
  final Map<String, int> _sizes = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    TranscribeJob.current.addListener(_load);
  }

  @override
  void dispose() {
    TranscribeJob.current.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await Store.i.list();
    _sizes.clear();
    for (final m in list) {
      _sizes[m.id] = Store.i.totalBytes(m);
    }
    if (!mounted) return;
    setState(() {
      _meetings = list;
      _loading = false;
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MeetNote Lite'),
        actions: [
          IconButton(
            tooltip: 'Ngôn ngữ và gói chép lời',
            icon: const Icon(Icons.translate),
            onPressed: () => _open(const PacksScreen()),
          ),
          IconButton(
            tooltip: 'Dung lượng và dọn dẹp',
            icon: const Icon(Icons.storage),
            onPressed: () => _open(const StorageScreen()),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => _open(
              v == 'templates' ? const TemplatesScreen() : const AboutScreen(),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'templates', child: Text('Câu lệnh gửi cho AI')),
              PopupMenuItem(value: 'about', child: Text('Quyền riêng tư và điều khoản')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.mic),
        label: const Text('Ghi âm'),
        onPressed: () => _open(const RecordScreen()),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _meetings.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Chưa có cuộc họp nào. Bấm Ghi âm để bắt đầu.\n\n'
                      'Âm thanh và lời chép chỉ nằm trên máy này.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 96),
                    itemCount: _meetings.length,
                    itemBuilder: (_, i) => _card(_meetings[i]),
                  ),
                ),
    );
  }

  Widget _card(Meeting m) {
    final d = m.created;
    String two(int v) => v.toString().padLeft(2, '0');
    final when =
        '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
    final status = switch (m.status) {
      'transcribing' => 'Đang chép lời…',
      'failed' => 'Chép lời lỗi',
      'recorded' => 'Chưa chép lời',
      _ => m.speakerCount > 0 ? '${m.speakerCount} người nói' : '',
    };
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: InkWell(
        onTap: () => _open(MeetingScreen(meeting: m)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.name.isEmpty ? 'Cuộc họp $when' : m.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                [
                  when,
                  clock(m.durationSec),
                  langOf(m.language).name,
                  if (m.project.isNotEmpty) m.project,
                  sizeLabel(_sizes[m.id] ?? 0),
                  if (status.isNotEmpty) status,
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (m.firstLine.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  m.firstLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
