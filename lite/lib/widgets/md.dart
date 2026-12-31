import 'package:material_ui/material_ui.dart';

/// A small reader for the Markdown the legal texts and the guide use:
/// headings, bullet and numbered lines, simple tables and **bold**.
List<Widget> renderMarkdown(BuildContext context, String md) {
  final t = Theme.of(context).textTheme;
  String plain(String s) => s.replaceAll('**', '');
  final out = <Widget>[];
  for (final raw in md.split('\n')) {
    final l = raw.trimRight();
    if (l.isEmpty) {
      out.add(const SizedBox(height: 8));
    } else if (l.startsWith('# ')) {
      out.add(Text(plain(l.substring(2)), style: t.titleLarge));
    } else if (l.startsWith('## ')) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(plain(l.substring(3)), style: t.titleMedium),
      ));
    } else if (l.startsWith('|')) {
      if (RegExp(r'^\|[\s\-|]+\|$').hasMatch(l)) continue;
      final cells = l.split('|').map((c) => c.trim()).where((c) => c.isNotEmpty);
      out.add(Text('• ${plain(cells.join(' · '))}'));
    } else if (l.startsWith('- ')) {
      out.add(Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text('• ${plain(l.substring(2))}'),
      ));
    } else {
      out.add(Text(plain(l)));
    }
  }
  return out;
}

/// A screen showing one Markdown asset.
class MarkdownScreen extends StatelessWidget {
  const MarkdownScreen({super.key, required this.title, required this.load});
  final String title;
  final Future<String> Function() load;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: FutureBuilder<String>(
        future: load(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: renderMarkdown(context, snap.data!),
            ),
          );
        },
      ),
    );
  }
}
