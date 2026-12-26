import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../platform.dart';
import '../services/ai_prompts.dart';
import '../services/my_prompts.dart';
import '../services/prompts.dart' show chatWebApps;
import '../services/share_ai.dart';
import '../settings.dart';
import 'guide_pulse.dart';
import 'prompt_screen.dart';
import 'spotlight.dart';

const _groupIcons = {
  AiGroup.common: Icons.apps_outlined,
  AiGroup.business: Icons.handshake_outlined,
  AiGroup.factory: Icons.precision_manufacturing_outlined,
  AiGroup.build: Icons.engineering_outlined,
  AiGroup.people: Icons.school_outlined,
  AiGroup.expert: Icons.workspace_premium_outlined,
};

/// The two steps to a report from an AI app, at the bottom of a meeting:
/// choose the kind of report, then send. The button to tap next glows.
class AiSendBar extends StatelessWidget {
  const AiSendBar({
    super.key,
    required this.report,
    required this.sent,
    this.quiet = false,
    required this.onPick,
    required this.onSend,
    required this.onChangeApp,
    this.kept = false,
  });

  /// The kind chosen; null before the first step.
  final AiReport? report;

  /// Already sent as it is: nothing more to point at.
  final bool sent;

  /// Do not point at the first step: the meeting has a report already.
  final bool quiet;

  /// The kind comes from "don't ask again": ready to send, no guiding.
  final bool kept;
  final VoidCallback onPick;
  final VoidCallback onSend;
  final VoidCallback onChangeApp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = report;
    final app = keptAiApp();
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
    );
    Widget label(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!sent && !(quiet && r == null)) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        r == null
                            ? t('ai_guide_pick')
                            : t(kept ? 'ai_ready' : 'ai_guide_send')
                                  .replaceAll('{x}', t(r.nameKey)),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (app == null) const SizedBox(height: 10),
                  ],
                  if (app != null)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.center,
                      children: [
                        Text(
                          t('ai_to_app').replaceAll('{a}', app.name),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('ai_change_app'),
                          onPressed: onChangeApp,
                          child: Text(t('ai_change_app')),
                        ),
                      ],
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Spotlight(
                          id: 'ai_pick',
                          text: t('spot_ai_pick'),
                          when: r == null && !quiet,
                          onTap: onPick,
                          child: GuidePulse(
                            active: r == null && !quiet,
                            child: OutlinedButton.icon(
                              key: const ValueKey('ai_pick'),
                              style: style.copyWith(
                                backgroundColor: WidgetStatePropertyAll(
                                  theme.colorScheme.surface,
                                ),
                              ),
                              onPressed: onPick,
                              icon: Icon(
                                r == null
                                    ? Icons.checklist
                                    : Icons.check_circle,
                              ),
                              label: label(
                                r == null ? t('ai_pick') : t(r.nameKey),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Spotlight(
                          id: 'ai_send',
                          text: t('spot_ai_send'),
                          when: r != null && !sent && !kept,
                          follows: true,
                          onTap: onSend,
                          child: GuidePulse(
                            active: r != null && !sent && !kept,
                            child: FilledButton.icon(
                              key: const ValueKey('ai_send'),
                              style: style,
                              onPressed: onSend,
                              icon: const Icon(Icons.send),
                              label: label(t('ai_send')),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The kind of report kept with "don't ask again"; null: ask.
AiReport? keptAiReport() {
  final s = Settings.instance;
  return aiReportOf(s.aiReport, customTemplate: s.customTemplate);
}

/// The AI app kept with "don't ask again"; null: ask.
AiApp? keptAiApp() {
  final v = Settings.instance.aiApp;
  final cut = v.indexOf('|');
  return cut < 0 ? null : (name: v.substring(0, cut), id: v.substring(cut + 1));
}

/// Asks which kind of report the AI app should write: the ones used last,
/// then all of them by trade. [lang] is the language of the report.
/// The tick under the list keeps the answer for every meeting, or goes
/// back to asking. [keep] starts it ticked. Null when closed.
Future<AiReport?> pickAiReport(
  BuildContext context, {
  required String lang,
  bool keep = false,
}) async {
  final s = Settings.instance;
  final pick = await showDialog<(AiReport, bool)>(
    context: context,
    builder: (_) => _AiReportDialog(lang, keep || s.aiReport.isNotEmpty),
  );
  if (pick == null) return null;
  final (r, always) = pick;
  await s.set('aiReport', always ? r.id : '');
  await s.set('aiRecent', rememberReport(s.aiRecent, r.id));
  return r;
}

/// The same list to read, edit or lock the instructions of each kind.
Future<void> managePrompts(BuildContext context, String lang) => showDialog(
  context: context,
  builder: (_) => _AiReportDialog(lang, false, manage: true),
);

class _AiReportDialog extends StatefulWidget {
  const _AiReportDialog(this.lang, this.keep, {this.manage = false});
  final String lang;
  final bool keep;
  final bool manage;

  @override
  State<_AiReportDialog> createState() => _AiReportDialogState();
}

class _AiReportDialogState extends State<_AiReportDialog> {
  /// Null shows every group.
  AiGroup? _group;
  late bool _keep = widget.keep;

  /// The instructions, to read or edit; back here afterwards unless the
  /// user takes this kind of report.
  Future<void> _look(AiReport r) async {
    final use = await openPrompt(
      context,
      r,
      widget.lang,
      choose: !widget.manage,
    );
    if (!mounted) return;
    use ? Navigator.pop(context, (r, _keep)) : setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = Settings.instance;
    final own = aiReportOf(customReportId, customTemplate: s.customTemplate);
    final recent = [
      for (final id in s.aiRecent.split(','))
        ?aiReportOf(id, customTemplate: s.customTemplate),
    ];
    Widget row(AiReport r, {bool again = false}) {
      final outline = r.id == customReportId
          ? s.customTemplate.trim()
          : r.outline(s.effectiveUiLang);
      final sub = [if (promptEdited(r)) t('ai_edited'), ?outline].join(' · ');
      return ListTile(
        key: ValueKey('${again ? 'ai_again' : 'ai'}_${r.id}'),
        contentPadding: const EdgeInsets.only(left: 24, right: 12),
        leading: Icon(
          r.id == customReportId ? Icons.edit_note : _groupIcons[r.group],
          color: theme.colorScheme.primary,
        ),
        title: Text(t(r.nameKey)),
        subtitle: sub.isEmpty
            ? null
            : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          tooltip: t('ai_see'),
          icon: Icon(
            r.id == customReportId
                ? Icons.visibility_outlined
                : Icons.edit_outlined,
          ),
          onPressed: () => _look(r),
        ),
        onTap: widget.manage
            ? () => _look(r)
            : () => Navigator.pop(context, (r, _keep)),
      );
    }

    Widget head(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return AlertDialog(
      title: Text(t(widget.manage ? 'ai_prompts' : 'ai_pick_title')),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.only(top: 12),
      content: SizedBox(
        width: 560,
        height: 640,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                spacing: 8,
                children: [
                  for (final g in [null, ...AiGroup.values])
                    ChoiceChip(
                      key: ValueKey('ai_g_${g?.name ?? 'all'}'),
                      label: Text(t(g == null ? 'ai_all' : 'ai_g_${g.name}')),
                      selected: _group == g,
                      onSelected: (_) => setState(() => _group = g),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  // A new group starts at its top.
                  key: ValueKey(_group),
                  children: [
                    if (_group == null && recent.isNotEmpty) ...[
                      head(t('ai_used')),
                      for (final r in recent) row(r, again: true),
                    ],
                    for (final g in AiGroup.values)
                      if (_group == null || _group == g) ...[
                        head(t('ai_g_${g.name}')),
                        if (g == AiGroup.common && own != null) row(own),
                        for (final r in aiReports)
                          if (r.group == g) row(r),
                      ],
                  ],
                ),
              ),
            ),
            if (!widget.manage)
              _KeepTick(
                text: t('ai_always'),
                value: _keep,
                onChanged: (v) => setState(() => _keep = v),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t(widget.manage ? 'prep_done' : 'cancel')),
        ),
      ],
    );
  }
}

/// "Always use this, don't ask again" under a list of choices.
class _KeepTick extends StatelessWidget {
  const _KeepTick({
    required this.text,
    required this.value,
    required this.onChanged,
  });
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: CheckboxListTile(
      key: const ValueKey('ai_keep'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(text),
      value: value,
      onChanged: (v) => onChanged(v ?? false),
    ),
  );
}

/// Where a meeting can be sent: the AI apps on this phone; on a computer
/// the chat pages, opened in the browser (the id is the address).
Future<List<AiApp>> aiAppChoices() async => isDesktop
    ? [for (final (name, url) in chatWebApps) (id: url, name: name)]
    : await installedAiApps();

/// Asks which of [apps] gets the meeting. On a phone the last answer is
/// "another app", with an empty id: the system's share sheet. The tick
/// keeps the answer, or goes back to asking. Null when closed.
Future<AiApp?> pickAiApp(
  BuildContext context,
  List<AiApp> apps, {
  bool keep = false,
}) async {
  final s = Settings.instance;
  var always = keep || s.aiApp.isNotEmpty;
  final pick = await showDialog<AiApp>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SimpleDialog(
        title: Text(t('chat_app_pick')),
        children: [
          for (final a in [
            ...apps,
            if (!isDesktop) (id: '', name: t('ai_other_app')),
          ])
            SimpleDialogOption(
              key: ValueKey('ai_app_${a.name}'),
              onPressed: () => Navigator.pop(c, a),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  a.id.isEmpty
                      ? Icons.more_horiz
                      : isDesktop
                      ? Icons.open_in_new
                      : Icons.auto_awesome_outlined,
                ),
                title: Text(a.name),
              ),
            ),
          if (isPlayEdition)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Text(
                t('ai_send_note'),
                key: const ValueKey('ai_send_note'),
                style: Theme.of(c).textTheme.bodySmall,
              ),
            ),
          _KeepTick(
            text: t('ai_always_app'),
            value: always,
            onChanged: (v) => set(() => always = v),
          ),
        ],
      ),
    ),
  );
  if (pick == null) return null;
  // The share sheet is a question of its own: nothing to keep.
  await s.set(
    'aiApp',
    always && pick.id.isNotEmpty ? '${pick.name}|${pick.id}' : '',
  );
  return pick;
}
