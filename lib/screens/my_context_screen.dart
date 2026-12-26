/// "My context": who the user is and what their work is about, filled in by
/// tapping. Suggestions come from the meetings on the device; nothing is
/// added before the user agrees.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../projects.dart';
import '../services/my_context.dart';
import '../settings.dart';
import '../storage.dart';
import 'settings_screen.dart';
import 'widgets.dart';
import 'spotlight.dart';

void openMyContext(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const MyContextScreen()));

/// The entry as shown: a choice by its name, the rest as written.
String contextLabel(ContextItem x) => contextText(x.kind, x.text);

String contextText(ContextKind k, String text) => switch (k) {
  ContextKind.meetings => t('type_$text'),
  _ when k.isChoice => t('ctx_${k.name}_$text'),
  _ => text,
};

/// "3 entries · Project manager, ACME", for the settings menu.
String contextSummary(MyContext c) => c.isEmpty
    ? t('ctx_desc')
    : [
        t('ctx_count').replaceAll('{n}', '${c.items.length}'),
        c.items.take(3).map(contextLabel).join(', '),
      ].join(' · ');

List<ContextSuggestion> _suggest(List<Meeting> meetings, DateTime now) {
  final s = Settings.instance;
  return suggestContext(
    meetings,
    ProjectStore.instance.tree,
    s.myContext,
    known: s.glossary,
    now: now,
  );
}

class MyContextScreen extends StatefulWidget {
  const MyContextScreen({super.key});

  @override
  State<MyContextScreen> createState() => _MyContextScreenState();
}

class _MyContextScreenState extends State<MyContextScreen> {
  final _s = Settings.instance;
  List<ContextSuggestion> _offered = const [];
  final _yes = <ContextSuggestion>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // A round that is due is shown at once; otherwise the user asks for it.
    final now = DateTime.now();
    if (_s.contextWeeklyAt(now) && suggestionsDue(_s.contextCheckedAt, now)) {
      _analyse(asked: false);
    }
  }

  Future<void> _analyse({bool asked = true}) async {
    setState(() => _busy = true);
    var found = const <ContextSuggestion>[];
    try {
      await ProjectStore.instance.load();
      found = _suggest(await MeetingStore.instance.list(), DateTime.now());
    } catch (e) {
      debugPrint('my context: $e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _offered = found;
      _yes
        ..clear()
        ..addAll(found);
    });
    if (asked && found.isEmpty) _say(t('ctx_none'));
  }

  void _say(String text, {MyContext? undo}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          // Goes away by itself: it covers the note at the end of the page.
          persist: false,
          action: undo == null
              ? null
              : SnackBarAction(
                  label: t('undo'),
                  onPressed: () => _s.setMyContext(undo),
                ),
        ),
      );
  }

  Future<void> _answer() async {
    final before = _s.myContext, now = DateTime.now();
    final offered = _offered, yes = {..._yes};
    setState(() => _offered = const []);
    await _s.setMyContext(answerSuggestions(before, offered, yes, now: now));
    await _s.setContextChecked(now);
    if (mounted) _say(t('ctx_applied'), undo: before);
  }

  Future<void> _later() async {
    setState(() => _offered = const []);
    await _s.setContextChecked(DateTime.now());
  }

  Future<void> _remove(ContextItem x) async {
    final before = _s.myContext;
    await _s.setMyContext(before.remove([x]));
    if (mounted) {
      _say('${t('delete')}: ${contextLabel(x)}', undo: before);
    }
  }

  Future<void> _add(ContextKind kind) async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('ctx_k_${kind.name}')),
        content: TextField(
          key: const ValueKey('ctx_text'),
          controller: c,
          autofocus: true,
          maxLength: 50,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(t('ctx_add')),
          ),
        ],
      ),
    );
    disposeAfterDialog(c);
    if (text == null || text.trim().isEmpty) return;
    await _s.setMyContext(_s.myContext.add([ContextItem(kind, text)]));
  }

  Widget _section(ContextKind kind) {
    final c = _s.myContext;
    final items = c.of(kind).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(t('ctx_k_${kind.name}')),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (kind.isChoice)
              for (final x in kind.choices)
                FilterChip(
                  key: ValueKey('ctx_${kind.name}_$x'),
                  label: Text(contextText(kind, x)),
                  selected: c.has(kind, x),
                  onSelected: (v) {
                    final item = ContextItem(kind, x);
                    _s.setMyContext(v ? c.add([item]) : c.remove([item]));
                  },
                )
            else ...[
              for (final x in items)
                InputChip(
                  label: Text(x.text),
                  deleteButtonTooltipMessage: t('delete'),
                  onDeleted: () => _remove(x),
                ),
              // The user has one name.
              if (kind != ContextKind.name || items.isEmpty)
                ActionChip(
                  key: ValueKey('ctx_add_${kind.name}'),
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(t('ctx_add')),
                  onPressed: () => _add(kind),
                ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _suggestions() {
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('ctx_suggestions'),
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      color: theme.colorScheme.secondaryContainer,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('ctx_suggest_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(t('ctx_suggest_hint'), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            for (final x in _offered)
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _yes.contains(x),
                title: Text(
                  contextLabel(x.item),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    decoration: x.remove ? TextDecoration.lineThrough : null,
                  ),
                ),
                subtitle: Text(
                  t(x.remove ? 'ctx_unused' : 'ctx_seen')
                      .replaceAll('{kind}', t('ctx_k_${x.item.kind.name}'))
                      .replaceAll(
                        '{n}',
                        '${x.remove ? suggestDays : x.meetings}',
                      ),
                ),
                onChanged: (v) =>
                    setState(() => v == true ? _yes.add(x) : _yes.remove(x)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(onPressed: _later, child: Text(t('later'))),
                  FilledButton(
                    key: const ValueKey('ctx_apply'),
                    onPressed: _answer,
                    child: Text(t('ctx_apply')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _s,
    builder: (context, _) {
      final now = DateTime.now();
      final end = _s.myContext.trialEnd;
      final trial =
          _s.contextWeekly == null && _s.contextWeeklyAt(now) && end != null;
      return Scaffold(
        appBar: AppBar(title: Text(t('ctx_title'))),
        body: Readable(
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t('ctx_privacy'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (_offered.isNotEmpty)
                    _suggestions()
                  else
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('ctx_now'),
                          icon: const Icon(Icons.auto_awesome),
                          label: Text(t('ctx_now')),
                          onPressed: _busy ? null : _analyse,
                        ),
                      ),
                    ),
                  SwitchListTile(
                    key: const ValueKey('ctx_weekly'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('ctx_weekly')),
                    subtitle: Text(
                      trial
                          ? t('ctx_weekly_trial').replaceAll(
                              '{date}',
                              '${end.day.toString().padLeft(2, '0')}/'
                                  '${end.month.toString().padLeft(2, '0')}/'
                                  '${end.year}',
                            )
                          : t('ctx_weekly_desc'),
                    ),
                    value: _s.contextWeeklyAt(now),
                    onChanged: (v) => _s.setBool('contextWeekly', v),
                  ),
                  for (final k in const [
                    ContextKind.role,
                    ContextKind.field,
                    ContextKind.report,
                    ContextKind.meetings,
                    ContextKind.name,
                    ContextKind.company,
                    ContextKind.partner,
                    ContextKind.project,
                    ContextKind.person,
                    ContextKind.term,
                  ])
                    _section(k),
                  SectionTitle(t('ctx_note')),
                  const SizedBox(height: 4),
                  glossaryField(),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// On the home screen once a week: what the app would add, one tap away.
class ContextSuggestCard extends StatefulWidget {
  const ContextSuggestCard({super.key, required this.meetings});
  final List<Meeting> meetings;

  @override
  State<ContextSuggestCard> createState() => _ContextSuggestCardState();
}

class _ContextSuggestCardState extends State<ContextSuggestCard> {
  final _s = Settings.instance;
  List<ContextSuggestion> _found = const [];

  @override
  void initState() {
    super.initState();
    _s.addListener(_changed);
    ProjectStore.instance.addListener(_changed);
    _look();
  }

  @override
  void didUpdateWidget(ContextSuggestCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.meetings, widget.meetings)) _look();
  }

  @override
  void dispose() {
    _s.removeListener(_changed);
    ProjectStore.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(_look);
  }

  void _look() {
    final now = DateTime.now();
    _found = _s.contextWeeklyAt(now) && suggestionsDue(_s.contextCheckedAt, now)
        ? _suggest(widget.meetings, now)
        : const [];
  }

  @override
  Widget build(BuildContext context) {
    if (_found.isEmpty) return const SizedBox.shrink();
    return Spotlight(
      id: 'context',
      text: t('spot_context'),
      radius: 12,
      onTap: () => openMyContext(context),
      child: Card.outlined(
        key: const ValueKey('ctx_home'),
        margin: const EdgeInsets.only(top: 4, bottom: 4),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: true,
          leading: Icon(
            Icons.lightbulb_outline,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(t('ctx_home').replaceAll('{n}', '${_found.length}')),
          subtitle: Text(
            _found.map((x) => contextLabel(x.item)).join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: t('later'),
            icon: const Icon(Icons.close),
            onPressed: () => _s.setContextChecked(DateTime.now()),
          ),
          onTap: () => openMyContext(context),
        ),
      ),
    );
  }
}
