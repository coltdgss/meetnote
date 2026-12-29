import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../legal.dart';
import '../services/account.dart';
import '../services/improve.dart';
import 'legal_screen.dart' show openLegalDoc;
import 'widgets.dart';

/// The optional part of the first-run screen: help improve the app. Kept
/// apart from the terms, both switches off, and the app works the same
/// either way.
class ImproveOffer extends StatelessWidget {
  const ImproveOffer({
    super.key,
    required this.words,
    required this.counts,
    required this.onWords,
    required this.onCounts,
  });

  final bool words;
  final bool counts;
  final ValueChanged<bool> onWords;
  final ValueChanged<bool> onCounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('improve_offer'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(t('improve_offer_desc')),
            SwitchListTile(
              key: const ValueKey('improve_offer_words'),
              contentPadding: EdgeInsets.zero,
              title: Text(t('improve_words')),
              subtitle: Text(t('improve_words_desc')),
              value: words,
              onChanged: onWords,
            ),
            SwitchListTile(
              key: const ValueKey('improve_offer_counts'),
              contentPadding: EdgeInsets.zero,
              title: Text(t('share_counts')),
              subtitle: Text(t('share_counts_desc')),
              value: counts,
              onChanged: onCounts,
            ),
            TextButton(
              key: const ValueKey('improve_offer_more'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  scrollable: true,
                  title: Text(t('improve_what')),
                  content: const _WhatIsSent(),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(MaterialLocalizations.of(c).closeButtonLabel),
                    ),
                  ],
                ),
              ),
              child: Text(t('improve_what')),
            ),
          ],
        ),
      ),
    );
  }
}

/// What goes, what never goes and for how long.
class _WhatIsSent extends StatelessWidget {
  const _WhatIsSent();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (icon, key) in const [
        (Icons.upload_outlined, 'improve_sent'),
        (Icons.block, 'improve_never'),
        (Icons.groups_outlined, 'improve_use'),
        (Icons.undo, 'improve_stop'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(t(key))),
            ],
          ),
        ),
    ],
  );
}

/// Opens [ImproveScreen]; nothing in the full edition, which has no server.
class ImproveTile extends StatelessWidget {
  const ImproveTile({super.key});

  @override
  Widget build(BuildContext context) => !isPlayEdition
      ? const SizedBox.shrink()
      : ListenableBuilder(
          listenable: Improve.instance,
          builder: (context, _) => ListTile(
            key: const ValueKey('open_improve'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.volunteer_activism_outlined),
            title: Text(t('improve_title')),
            subtitle: Text(
              t(Improve.instance.on ? 'improve_is_on' : 'improve_is_off'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ImproveScreen())),
          ),
        );
}

/// Turn sharing on or off, see what waits and what was sent, and suggest an
/// improvement.
class ImproveScreen extends StatelessWidget {
  const ImproveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final i = Improve.instance;
    final head = Theme.of(context).textTheme.titleSmall;
    return Scaffold(
      appBar: AppBar(title: Text(t('improve_title'))),
      body: ListenableBuilder(
        listenable: i,
        builder: (context, _) => Readable(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SwitchListTile(
                key: const ValueKey('improve_on'),
                contentPadding: EdgeInsets.zero,
                title: Text(t('improve_words')),
                subtitle: Text(t('improve_words_desc')),
                value: i.on,
                onChanged: i.setOn,
              ),
              if (i.on && i.agreedAt != null)
                Text(
                  t('improve_agreed').replaceAll(
                    '{t}',
                    MaterialLocalizations.of(context)
                        .formatShortDate(i.agreedAt!),
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (i.forgetting)
                Text(
                  t('improve_deleting'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 16),
              const _WhatIsSent(),
              TextButton(
                onPressed: () => openLegalDoc(context, LegalDoc.privacy),
                child: Text(t('legal_privacy')),
              ),
              if (i.on) ...[
                const Divider(),
                Text(t('improve_waiting'), style: head),
                if (i.waiting.isEmpty)
                  Text(t('improve_nothing'))
                else
                  for (final w in i.waiting.reversed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${w.wrong} → ${w.right}'),
                      trailing: IconButton(
                        tooltip: t('delete'),
                        icon: const Icon(Icons.close),
                        onPressed: () => i.drop(w.wrong, w.right),
                      ),
                    ),
              ],
              if (i.sent.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(t('improve_done'), style: head),
                for (final w in i.sent.reversed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text('${w.wrong} → ${w.right}'),
                  ),
              ],
              const Divider(height: 32),
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: IdeaButton(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Suggest an improvement": goes to the publisher without this install's
/// number.
class IdeaButton extends StatelessWidget {
  const IdeaButton({super.key});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const ValueKey('send_idea'),
    icon: const Icon(Icons.lightbulb_outline),
    label: Text(t('idea_button')),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _IdeaSheet(),
    ),
  );
}

class _IdeaSheet extends StatefulWidget {
  const _IdeaSheet();

  @override
  State<_IdeaSheet> createState() => _IdeaSheetState();
}

class _IdeaSheetState extends State<_IdeaSheet> {
  final _text = TextEditingController();
  String _topic = ideaTopics.first;
  bool _busy = false;
  bool _failed = false;

  /// The suggestion's number once the server has it.
  String? _sent;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    String? id;
    try {
      id = await Account.instance.sendIdea(topic: _topic, text: _text.text);
    } catch (e) {
      debugPrint('idea not sent: $e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = id;
      _failed = id == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('idea_button'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            if (_sent case final id?)
              SelectableText(t('idea_thanks').replaceAll('{id}', id))
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final x in ideaTopics)
                    ChoiceChip(
                      label: Text(t('idea_$x')),
                      selected: _topic == x,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _topic = x),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                minLines: 3,
                maxLines: 8,
                maxLength: 2000,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: t('idea_text'),
                  border: const OutlineInputBorder(),
                ),
              ),
              Text(t('idea_desc'), style: theme.textTheme.bodySmall),
              if (_failed)
                Text(
                  t('air_failed'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _sent != null
                  ? FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        MaterialLocalizations.of(context).closeButtonLabel,
                      ),
                    )
                  : FilledButton(
                      key: const ValueKey('idea_send'),
                      onPressed: _busy || _text.text.trim().isEmpty
                          ? null
                          : _send,
                      child: Text(t('idea_send')),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
