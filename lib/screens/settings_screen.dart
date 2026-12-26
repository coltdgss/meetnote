import '../services/bug_report.dart';
import '../services/model_credits.dart';

import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:io';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../platform.dart';
import '../services/account.dart';
import '../services/key_check.dart';
import '../services/openrouter_auth.dart';
import '../services/learning.dart';
import '../services/calendar.dart';
import '../services/google_desktop_auth.dart';
import '../services/prompts.dart';
import '../services/recorder.dart';
import '../services/reminders.dart';
import '../services/system_audio.dart';
import '../services/sync.dart';
import '../services/update_check.dart';
import '../services/usage.dart';
import '../settings.dart';
import '../version.dart';
import 'battery_guide.dart';
import 'call_guide.dart';
import 'consent_check.dart';
import 'dictionary_screen.dart';
import 'language_packs_screen.dart';
import 'legal_screen.dart';
import 'meeting_lang_picker.dart';
import 'people_screen.dart';
import 'plans_screen.dart';
import 'ready_tips.dart';
import 'sync_screen.dart';
import 'widgets.dart';
import '../search.dart';
import '../languages.dart';

part 'settings/settings_about.dart';
part 'settings/settings_fields.dart';
part 'settings/settings_pages.dart';
part 'settings/settings_usage.dart';

/// Settings start as a short menu: a card saying whether the app is ready
/// to record, then one row per topic with its current choice. Each row
/// opens a page with the main choices first and the rest folded under
/// "Advanced"; a search box finds any setting by name.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        s,
        Usage.instance,
        SyncService.instance,
        Account.instance,
      ]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(t('settings')),
          actions: [
            IconButton(
              key: const ValueKey('settings_search'),
              tooltip: t('search_settings'),
              icon: const Icon(Icons.search),
              onPressed: () => showSearch<void>(
                context: context,
                delegate: _SettingsSearch(),
              ),
            ),
          ],
        ),
        body: Readable(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _StatusCard(),
                for (final group in _menu)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (i, page) in group.indexed) ...[
                          if (i > 0) const Divider(height: 1, indent: 72),
                          _MenuRow(page),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens one settings page by name: ai, language, recording, minutes,
/// people, backup or about.
void openSettingsPage(BuildContext context, String page) =>
    _PageId.values.byName(page).open(context);

/// The menu rows, in cards of related topics.
const _menu = [
  [_PageId.ai, _PageId.language],
  [_PageId.recording, _PageId.minutes, _PageId.people],
  [_PageId.backup, _PageId.about],
];

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.page);
  final _PageId page;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = page.summary();
    return ListTile(
      key: ValueKey('page_${page.name}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        child: Icon(page.icon, color: theme.colorScheme.primary),
      ),
      title: Text(page.title, style: theme.textTheme.titleMedium),
      subtitle: summary.isEmpty
          ? null
          : Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => page.open(context),
    );
  }
}

/// What a recording made now gets: who transcribes it and who writes the
/// report, or that the report still needs a key. Shows what this month (or today, on the free plan) used.
class _StatusCard extends StatelessWidget {
  const _StatusCard();

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final u = Usage.instance;
    final theme = Theme.of(context);
    // Without a key the app still records and transcribes on the device:
    // only the AI report is missing.
    final ready = s.llmChain.isNotEmpty;
    final onDevice =
        s.liveStt == 'local' || !s.hasKey(Settings.keyFor(s.effectiveStt));
    final lines = <String>[
      {
        onDevice ? t('on_device') : providerLabel(s.effectiveStt),
        if (ready) providerLabel(s.effectiveLlm),
      }.join(' + '),
      if (!ready) t('status_no_ai'),
      if (isPlayEdition)
        planSummary()
      else if (ready)
        s.isFree
            ? t('status_free_left').replaceAll('{n}', '${u.freeRequestsLeft}')
            : [
                t('status_month')
                    .replaceAll('{spent}', fmtUsd(u.spentThisMonth)),
                if (u.monthlyBudget > 0) fmtUsd(u.monthlyBudget),
              ].join(' / '),
    ];
    final fg = ready
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSecondaryContainer;
    return Card(
      key: const ValueKey('settings_status'),
      margin: const EdgeInsets.only(bottom: 16),
      color: ready
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.secondaryContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: ready ? null : () => _PageId.ai.open(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                ready ? Icons.check_circle : Icons.check_circle_outline,
                size: 32,
                color: ready ? theme.colorScheme.primary : fg,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('status_ready'),
                      style: theme.textTheme.titleMedium?.copyWith(color: fg),
                    ),
                    const SizedBox(height: 2),
                    for (final l in lines) Text(l, style: TextStyle(color: fg)),
                  ],
                ),
              ),
              if (!ready) Icon(Icons.chevron_right, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

/// One topic's page: its main choices, then "Advanced" folded.
class _SettingsPage extends StatelessWidget {
  const _SettingsPage(this.page, {this.openAdvanced = false});
  final _PageId page;
  final bool openAdvanced;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Settings.instance, Usage.instance]),
    builder: (context, _) {
      final advanced = page.advanced(context);
      return Scaffold(
        appBar: AppBar(title: Text(page.title)),
        body: Readable(
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                ...page.basic(context),
                if (advanced.isNotEmpty)
                  _Advanced(
                    summary: page.advancedSummary(),
                    initiallyOpen: openAdvanced,
                    children: advanced,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The less used settings of a page, closed until tapped.
class _Advanced extends StatefulWidget {
  const _Advanced({
    required this.summary,
    required this.children,
    this.initiallyOpen = false,
  });
  final String summary;
  final List<Widget> children;
  final bool initiallyOpen;

  @override
  State<_Advanced> createState() => _AdvancedState();
}

class _AdvancedState extends State<_Advanced> {
  late bool open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 12),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const ValueKey('advanced'),
          leading: const Icon(Icons.tune),
          title: Text(t('advanced')),
          subtitle: open ? null : Text(widget.summary),
          trailing: AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.expand_more),
          ),
          onTap: () => setState(() => open = !open),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: open
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.children,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    ),
  );
}

/// A small heading inside a page.
class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// Two or three short options side by side, one tap to change.
class _Segments extends StatelessWidget {
  const _Segments({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.help,
  });
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final e in options.entries)
                  ButtonSegment(value: e.key, label: Text(e.value)),
              ],
              selected: {value},
              onSelectionChanged: (v) => onChanged(v.first),
            ),
          ),
          if (help != null) ...[
            const SizedBox(height: 6),
            Text(help!, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Finds a setting by name, with or without Vietnamese accents, and opens
/// its page (with "Advanced" open when it is there).
class _SettingsSearch extends SearchDelegate<void> {
  _SettingsSearch() : super(searchFieldLabel: t('search_settings'));

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(icon: const Icon(Icons.close), onPressed: () => query = ''),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const BackButtonIcon(),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final q = foldText(query.trim());
    final hits = q.isEmpty
        ? const <_SearchEntry>[]
        : [
            for (final e in _searchIndex())
              if (foldText(e.label).contains(q) ||
                  foldText(e.page.title).contains(q))
                e,
          ];
    if (q.isNotEmpty && hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(t('search_none')),
      );
    }
    return ListView(
      children: [
        for (final e in hits)
          ListTile(
            leading: Icon(e.page.icon),
            title: Text(e.label),
            subtitle: Text(
              e.advanced ? '${e.page.title} › ${t('advanced')}' : e.page.title,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              close(context, null);
              e.page.open(context, openAdvanced: e.advanced);
            },
          ),
      ],
    );
  }
}

typedef _SearchEntry = ({String label, _PageId page, bool advanced});

/// Puts [value] in place [slot] of the quick-switch languages (empty: the
/// third is not used). Picking a language already in another place swaps
/// the two.
Future<void> _setQuickLang(int slot, String value) async {
  final s = Settings.instance;
  final all = [s.quickLangA, s.quickLangB, s.quickLangC];
  final other = value.isEmpty ? -1 : all.indexOf(value);
  if (other >= 0) all[other] = all[slot];
  all[slot] = value;
  await s.setQuickLangs(all);
  unawaited(prefetchQuickPacks());
}
