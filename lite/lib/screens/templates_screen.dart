import 'package:material_ui/material_ui.dart';

import '../prompts.dart';

class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});
  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
  List<PromptTemplate> _list = [];

  @override
  void initState() {
    super.initState();
    Prompts.load().then((v) {
      if (mounted) setState(() => _list = v);
    });
  }

  Future<void> _edit([int? i]) async {
    final t = i == null ? PromptTemplate('', '') : _list[i];
    final title = TextEditingController(text: t.title);
    final text = TextEditingController(text: t.text);
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(i == null ? 'Mẫu mới' : 'Sửa mẫu'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Tên mẫu')),
              const SizedBox(height: 8),
              TextField(
                controller: text,
                maxLines: 8,
                minLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Câu lệnh',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (i != null)
            TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: const Text('Xoá')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Lưu')),
        ],
      ),
    );
    if (r == null) return;
    setState(() {
      if (r == 'delete' && i != null) {
        _list.removeAt(i);
      } else if (title.text.trim().isNotEmpty && text.text.trim().isNotEmpty) {
        t.title = title.text.trim();
        t.text = text.text.trim();
        if (i == null) _list.add(t);
      }
    });
    await Prompts.save(_list);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Câu lệnh gửi cho AI'),
        actions: [
          TextButton(
            onPressed: () async {
              await Prompts.reset();
              final v = await Prompts.load();
              setState(() => _list = v);
            },
            child: const Text('Mẫu gốc'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        children: [
          for (final (i, t) in _list.indexed)
            ListTile(
              title: Text(t.title),
              subtitle: Text(t.text, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _edit(i),
            ),
        ],
      ),
    );
  }
}
