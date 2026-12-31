import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/dictionary.dart';
import '../settings.dart';
import 'widgets.dart';

/// Search the offline Japanese-Vietnamese dictionary.
class DictionaryScreen extends StatefulWidget {
  const DictionaryScreen({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  late final _c = TextEditingController(text: widget.initialQuery);
  Future<({List<DictEntry> ja, List<ViEntry> vi, List<NameEntry> names})>?
  _results;
  final _available = Dictionary.instance.available;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) _search(widget.initialQuery);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _search(String q) =>
      setState(() => _results = Dictionary.instance.search(q));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('dictionary')),
        actions: [
          IconButton(
            tooltip: t('dict_sources'),
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DictSourcesScreen()),
            ),
          ),
        ],
      ),
      body: Readable(
        child: SafeArea(
          child: FutureBuilder<bool>(
            future: _available,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.data != true) return _Unavailable();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _c,
                      autofocus: widget.initialQuery.isEmpty,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: t('dict_search_hint'),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.arrow_forward),
                          onPressed: () => _search(_c.text),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: _resultsView()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _resultsView() {
    if (_results == null) return const SizedBox();
    return FutureBuilder(
      future: _results,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final r = snap.data!;
        final ai = Settings.instance.termMeanings[_c.text.trim()];
        if (r.ja.isEmpty && r.vi.isEmpty && r.names.isEmpty && ai == null) {
          return Center(child: Text(t('dict_no_result')));
        }
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            if (ai != null && r.ja.isEmpty) AiMeaningCard(_c.text.trim(), ai),
            for (final n in r.names) NameCard(n),
            for (final e in r.vi) ViEntryCard(e),
            for (final e in r.ja) JaEntryCard(e),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _Unavailable extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(t('dict_unavailable'), textAlign: TextAlign.center),
    ),
  );
}

Future<void> _learn(BuildContext context, String term) async {
  await Settings.instance.learnTerms([term]);
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${t('dict_term_added')}: $term')));
  }
}

/// A Japanese word: writing, reading, Han-Viet and meanings.
class JaEntryCard extends StatelessWidget {
  const JaEntryCard(this.e, {super.key, this.showExamples = false});
  final DictEntry e;
  final bool showExamples;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: e.headword,
                          style: theme.textTheme.titleLarge,
                        ),
                        if (e.reading.isNotEmpty)
                          TextSpan(text: '  ${e.reading}'),
                        if (e.common)
                          TextSpan(
                            text: '  ★',
                            style: TextStyle(color: theme.colorScheme.primary),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('dict_add_term'),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  onPressed: () => _learn(context, e.headword),
                ),
              ],
            ),
            if (e.hanViet.isNotEmpty)
              Text(
                '${t('han_viet')}: ${e.hanViet.toUpperCase()}',
                style: TextStyle(
                  color: theme.colorScheme.tertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (e.kanji.length > 1 || e.kana.length > 1)
              Text(
                [...e.kanji.skip(1), ...e.kana.skip(1)].join('、'),
                style: small,
              ),
            for (final (i, v) in e.vi.indexed) SelectableText('${i + 1}. $v'),
            if (e.vi.isEmpty &&
                Settings.instance.termMeanings[e.headword] != null)
              SelectableText(
                '${t('ai_meaning')}: ${Settings.instance.termMeanings[e.headword]}',
              ),
            if (e.en.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SelectableText(
                  'EN: ${e.en.join(' · ')}',
                  style: e.vi.isEmpty ? null : small,
                ),
              ),
            if (showExamples) _Examples(e.headword),
          ],
        ),
      ),
    );
  }
}

/// A Vietnamese word with its Japanese translations.
class ViEntryCard extends StatelessWidget {
  const ViEntryCard(this.e, {super.key, this.showExamples = false});
  final ViEntry e;
  final bool showExamples;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(e.word, style: theme.textTheme.titleLarge),
                ),
                IconButton(
                  tooltip: t('dict_add_term'),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  onPressed: () => _learn(context, e.word),
                ),
              ],
            ),
            if (e.ja.isNotEmpty)
              SelectableText(
                '🇯🇵 ${e.ja.join('、')}',
                style: TextStyle(
                  color: theme.colorScheme.tertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            for (final (i, g) in e.gloss.indexed)
              SelectableText('${i + 1}. $g', style: theme.textTheme.bodySmall),
            if (showExamples) _Examples(e.word),
          ],
        ),
      ),
    );
  }
}

/// A Japanese name from JMnedict.
class NameCard extends StatelessWidget {
  const NameCard(this.n, {super.key});
  final NameEntry n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: const Icon(Icons.badge_outlined),
        title: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: n.text, style: theme.textTheme.titleLarge),
              TextSpan(text: '  ${n.kana}'),
            ],
          ),
        ),
        subtitle: Text(
          '${t('dict_name')} · ${n.type}${n.en.isEmpty ? '' : ' · ${n.en}'}',
        ),
        trailing: IconButton(
          tooltip: t('dict_add_term'),
          icon: const Icon(Icons.bookmark_add_outlined),
          onPressed: () => _learn(context, n.text),
        ),
      ),
    );
  }
}

/// A meaning the AI wrote for a term in an earlier meeting.
class AiMeaningCard extends StatelessWidget {
  const AiMeaningCard(this.term, this.meaning, {super.key});
  final String term;
  final String meaning;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: ListTile(
      leading: const Icon(Icons.auto_awesome_outlined),
      title: Text(term, style: Theme.of(context).textTheme.titleLarge),
      subtitle: SelectableText('${t('ai_meaning')}: $meaning'),
    ),
  );
}

class _Examples extends StatelessWidget {
  const _Examples(this.word);
  final String word;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Dictionary.instance.examples(word),
      builder: (context, snap) {
        final list = snap.data ?? const [];
        if (list.isEmpty) return const SizedBox();
        final small = Theme.of(context).textTheme.bodySmall;
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('dict_examples'), style: small),
              for (final (ja, vi) in list)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SelectableText('$ja\n→ $vi'),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The dictionary words in one transcript line, in a bottom sheet.
Future<void> showWordsInText(BuildContext context, String text) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => FutureBuilder(
        future: Dictionary.instance.available.then(
          (ok) async => ok ? await Dictionary.instance.wordsIn(text) : null,
        ),
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.data == null) return _Unavailable();
          final words = snap.data!;
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              Text(text, style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 8),
              if (words.isEmpty) Text(t('dict_no_result')),
              for (final w in words)
                if (w.vi != null)
                  ViEntryCard(w.vi!)
                else if (bestEntry(w.ja) case final e?)
                  JaEntryCard(e),
            ],
          );
        },
      ),
    ),
  );
}

/// Looks up one term (for example a term chip) with example sentences.
Future<void> showTermLookup(BuildContext context, String term) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => FutureBuilder(
        future: Dictionary.instance.available.then(
          (ok) async => ok ? await Dictionary.instance.search(term) : null,
        ),
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final r = snap.data;
          final ai = Settings.instance.termMeanings[term];
          if (r == null) {
            if (ai == null) return _Unavailable();
            return ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              children: [AiMeaningCard(term, ai)],
            );
          }
          final exact = [
            ...r.ja.where(
              (e) => e.kanji.contains(term) || e.kana.contains(term),
            ),
          ];
          // A name has no word entry: do not show words that only start
          // with the same characters.
          final ja =
              (exact.isEmpty && (r.names.isNotEmpty || ai != null)
                      ? <DictEntry>[]
                      : exact.isEmpty
                      ? r.ja
                      : exact)
                  .take(5)
                  .toList();
          final vi = r.vi
              .where((e) => e.word.toLowerCase() == term.toLowerCase())
              .toList();
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              if (ja.isEmpty && vi.isEmpty && r.names.isEmpty && ai == null)
                Text('$term: ${t('dict_no_result')}'),
              if (ai != null && ja.isEmpty) AiMeaningCard(term, ai),
              for (final n in r.names) NameCard(n),
              for (final (i, e) in vi.indexed)
                ViEntryCard(e, showExamples: i == 0),
              for (final (i, e) in ja.indexed)
                JaEntryCard(e, showExamples: i == 0),
              TextButton.icon(
                icon: const Icon(Icons.search),
                label: Text(t('dict_open')),
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DictionaryScreen(initialQuery: term),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Where the dictionary data comes from, as its licenses ask.
class DictSourcesScreen extends StatelessWidget {
  const DictSourcesScreen({super.key});

  static const sources = [
    (
      'JMdict / EDICT',
      'Electronic Dictionary Research and Development Group (EDRDG). '
          'Bản JSON: scriptin/jmdict-simplified.',
      'Creative Commons Attribution-ShareAlike 4.0',
      'https://www.edrdg.org/edrdg/license.html',
    ),
    (
      'Wiktionary tiếng Việt',
      'Các tác giả Wiktionary tiếng Việt; dữ liệu trích xuất bởi kaikki.org (wiktextract).',
      'CC BY-SA 4.0 / GFDL',
      'https://kaikki.org/viwiktionary/',
    ),
    (
      'Unihan (kVietnamese)',
      'Unicode, Inc. Âm Hán Việt của chữ Hán.',
      'Unicode License v3',
      'https://www.unicode.org/license.txt',
    ),
    (
      'Tatoeba',
      'Các tác giả Tatoeba. Câu ví dụ Nhật – Việt.',
      'CC BY 2.0 FR',
      'https://tatoeba.org/downloads',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(title: Text(t('dict_sources'))),
      body: Readable(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FutureBuilder(
                future: Dictionary.instance.meta(),
                builder: (context, snap) {
                  final m = snap.data ?? const <String, String>{};
                  if (m.isEmpty) return Text(t('dict_unavailable'));
                  return Text(
                    '${t('dict_status')}: ${m['ja_entries']} 日本語 · '
                    '${m['vi_entries']} tiếng Việt · ${m['han']} Hán Việt · '
                    '${m['examples']} ví dụ\nJMdict ${m['jmdict']} · '
                    'build ${m['version']}',
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(t('dict_sources_desc'), style: small),
              for (final (name, by, license, url) in sources) ...[
                SectionTitle(name),
                Text(by),
                Text('${t('license')}: $license'),
                SelectableText(url, style: small),
              ],
              const SizedBox(height: 16),
              Text(
                'This application uses the JMdict/EDICT dictionary files. These '
                'files are the property of the Electronic Dictionary Research '
                'and Development Group, and are used in conformance with the '
                "Group's licence.",
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
