import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../languages.dart';
import '../services/read_aloud.dart';
import '../settings.dart';
import '../voice_scripts.dart' show defaultScriptLang;
import 'language_packs_screen.dart';
import 'people_screen.dart' show recordVoiceSample;
import 'widgets.dart';

/// Read sentences made of your own words, so the app learns how they are
/// misheard. Everything happens on this device.
class ReadAloudScreen extends StatefulWidget {
  const ReadAloudScreen({super.key});

  @override
  State<ReadAloudScreen> createState() => _ReadAloudScreenState();
}

class _ReadAloudScreenState extends State<ReadAloudScreen> {
  final _store = ReadAloud.instance;
  final _word = TextEditingController();
  late String _lang = defaultScriptLang(
    Settings.instance.meetingLang,
    Settings.instance.effectiveUiLang,
  );

  /// Which group of words is shown.
  int _page = 0;
  bool _busy = false;
  bool? _ready;

  @override
  void initState() {
    super.initState();
    _store.load();
    _checkPack();
  }

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _checkPack() async {
    final lang = _lang;
    final r = await _store.ready(lang);
    if (mounted && lang == _lang) setState(() => _ready = r);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _addWord() async {
    final w = _word.text.trim();
    if (w.isEmpty) return;
    final s = Settings.instance;
    final old = s.glossary.trimRight();
    if (!readingTerms(s).any((x) => x.toLowerCase() == w.toLowerCase())) {
      await s.set('glossary', old.isEmpty ? w : '$old\n$w');
    }
    _word.clear();
    if (!mounted) return;
    // Show the sentence with the new word.
    final i = readingTerms(s)
        .indexWhere((x) => x.toLowerCase() == w.toLowerCase());
    setState(() => _page = i < 0 ? _page : i ~/ termsPerSentence);
  }

  Future<void> _read(List<String> terms) async {
    final path = await _store.newPath();
    if (!mounted) return;
    final done = await recordVoiceSample(
      context,
      text: readingSentence(_lang, terms),
      path: path,
    );
    if (done == null) return;
    await _check([await _store.add(_lang, terms, done)]);
  }

  /// Checks [list] and offers what was misheard as corrections.
  Future<void> _check(List<Reading> list) async {
    setState(() => _busy = true);
    final heard = <String, HeardTerm>{};
    try {
      for (final r in list) {
        // A pack removed since: that language cannot be checked now.
        if (list.length > 1 && !await _store.ready(r.lang)) continue;
        for (final h in await _store.check(r)) {
          // Read twice: the last reading counts.
          heard['${r.lang} ${h.term}'] = h;
        }
      }
    } catch (e) {
      if (mounted) _say(sayError(e));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (heard.isEmpty) return _say(t('read_pack'));
    final n = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ReadingResult(heard.values.toList()),
    );
    if (n != null && mounted) _say(t('read_saved').replaceAll('{n}', '$n'));
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t('read_delete_ask')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('delete')),
          ),
        ],
      ),
    );
    if (ok == true) await _store.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t('read_title'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([_store, Settings.instance]),
        builder: (context, _) {
          final all = readingTerms(Settings.instance);
          final pages = (all.length / termsPerSentence).ceil();
          final page = pages == 0 ? 0 : _page % pages;
          final terms = all
              .skip(page * termsPerSentence)
              .take(termsPerSentence)
              .toList();
          return Readable(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(t('read_desc')),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lock_outline, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t('read_private'))),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final l in appLanguages)
                      if (canReadAloud(l.code))
                        ChoiceChip(
                          label: Text(l.native),
                          selected: _lang == l.code,
                          onSelected: _busy
                              ? null
                              : (_) {
                                  setState(() {
                                    _lang = l.code;
                                    _ready = null;
                                  });
                                  _checkPack();
                                },
                        ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('read_word'),
                  controller: _word,
                  maxLength: 50,
                  onSubmitted: (_) => _addWord(),
                  decoration: InputDecoration(
                    labelText: t('read_add'),
                    helperText: t('read_add_help'),
                    helperMaxLines: 3,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      key: const ValueKey('read_add'),
                      tooltip: t('read_add'),
                      icon: const Icon(Icons.add),
                      onPressed: _addWord,
                    ),
                  ),
                ),
                if (terms.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(t('read_now'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      readingSentence(_lang, terms),
                      key: const ValueKey('read_sentence'),
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                    ),
                  ),
                  if (pages > 1)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _page = page + 1),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text('${t('sample_next')} (${page + 1}/$pages)'),
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (_ready == false)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.download_outlined),
                      title: Text(t('read_pack')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LanguagePacksScreen(),
                          ),
                        );
                        await _checkPack();
                      },
                    )
                  else
                    FilledButton.icon(
                      key: const ValueKey('read_start'),
                      onPressed: _busy || _ready == null
                          ? null
                          : () => _read(terms),
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.mic),
                      label: Text(t(_busy ? 'read_checking' : 'read_start')),
                    ),
                ],
                if (_store.readings.isNotEmpty) ...[
                  const Divider(height: 32),
                  Text(
                    t('read_kept')
                        .replaceAll('{n}', '${_store.readings.length}'),
                    style: theme.textTheme.titleSmall,
                  ),
                  for (final r in _store.readings.reversed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.terms.join(', ')),
                      subtitle: Text(
                        '${languageOf(r.lang)?.native ?? r.lang} · '
                        '${fmtDate(r.at)}',
                      ),
                      trailing: IconButton(
                        tooltip: t('delete'),
                        icon: const Icon(Icons.close),
                        onPressed: _busy ? null : () => _store.remove(r),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        key: const ValueKey('read_recheck'),
                        onPressed: _busy
                            ? null
                            : () => _check([..._store.readings]),
                        icon: const Icon(Icons.replay),
                        label: Text(t('read_recheck')),
                      ),
                      TextButton.icon(
                        key: const ValueKey('read_clear'),
                        onPressed: _busy ? null : _clear,
                        icon: const Icon(Icons.delete_outline),
                        label: Text(t('read_delete_all')),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// What was heard for each word; the ticked ones become corrections. Pops
/// with how many were saved.
class ReadingResult extends StatefulWidget {
  const ReadingResult(this.heard, {super.key});
  final List<HeardTerm> heard;

  @override
  State<ReadingResult> createState() => _ReadingResultState();
}

class _ReadingResultState extends State<ReadingResult> {
  late final _ticked = {
    for (final h in widget.heard)
      if (h.fixable && !h.common) h,
  };

  Future<void> _save() async {
    final s = Settings.instance;
    for (final h in _ticked) {
      await s.learnFix(h.heard!, h.term);
    }
    // They are only used while the app may learn from corrections.
    if (!s.autoGlossary) await s.setBool('autoGlossary', true);
    if (mounted) Navigator.pop(context, _ticked.length);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heard = widget.heard;
    final right = heard.where((h) => h.right).length;
    final wrong = heard.where((h) => h.fixable).toList();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t('read_score')
                  .replaceAll('{n}', '$right')
                  .replaceAll('{all}', '${heard.length}'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final h in heard)
              if (!h.fixable)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    h.right ? Icons.check_circle_outline : Icons.help_outline,
                    color: h.right ? theme.colorScheme.primary : null,
                  ),
                  title: Text(h.term),
                  subtitle: h.right ? null : Text(t('read_unclear')),
                ),
            if (wrong.isNotEmpty) ...[
              Text(t('read_tick')),
              for (final h in wrong)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _ticked.contains(h),
                  onChanged: (v) => setState(
                    () => v == true ? _ticked.add(h) : _ticked.remove(h),
                  ),
                  title: Text('${h.heard} → ${h.term}'),
                ),
              if (!Settings.instance.autoGlossary)
                Text(
                  t('read_turns_on').replaceAll('{x}', t('auto_glossary')),
                  style: theme.textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: wrong.isEmpty
                  ? FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        MaterialLocalizations.of(context).closeButtonLabel,
                      ),
                    )
                  : FilledButton(
                      key: const ValueKey('read_save'),
                      onPressed: _ticked.isEmpty ? null : _save,
                      child: Text(t('read_save')),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
