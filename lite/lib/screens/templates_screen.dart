import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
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
    final tpl = i == null ? PromptTemplate('', '') : _list[i];
    final title = TextEditingController(text: tpl.title);
    final text = TextEditingController(text: tpl.text);
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(i == null ? t('templates.new') : t('templates.edit')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: InputDecoration(labelText: t('templates.name')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: text,
                maxLines: 8,
                minLines: 4,
                decoration: InputDecoration(
                  labelText: t('templates.prompt'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (i != null)
            TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: Text(t('templates.delete'))),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('templates.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: Text(t('templates.save'))),
        ],
      ),
    );
    if (r == null) return;
    setState(() {
      if (r == 'delete' && i != null) {
        _list.removeAt(i);
      } else if (title.text.trim().isNotEmpty && text.text.trim().isNotEmpty) {
        tpl.title = title.text.trim();
        tpl.text = text.text.trim();
        if (i == null) _list.add(tpl);
      }
    });
    await Prompts.save(_list);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('templates.title')),
        actions: [
          TextButton(
            onPressed: () async {
              await Prompts.reset();
              final v = await Prompts.load();
              setState(() => _list = v);
            },
            child: Text(t('templates.reset')),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        children: [
          for (final (i, tpl) in _list.indexed)
            ListTile(
              title: Text(tpl.title),
              subtitle: Text(tpl.text, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => _edit(i),
            ),
        ],
      ),
    );
  }
}
