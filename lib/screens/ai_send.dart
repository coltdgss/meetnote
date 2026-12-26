import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/ai_prompts.dart';
import '../services/share_ai.dart';
import '../settings.dart';
import 'guide_pulse.dart';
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
  });

  /// The kind chosen; null before the first step.
  final AiReport? report;

  /// Already sent as it is: nothing more to point at.
  final bool sent;

  /// Do not point at the first step: the meeting has a report already.
  final bool quiet;
  final VoidCallback onPick;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = report;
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
                            : t('ai_guide_send')
                                  .replaceAll('{x}', t(r.nameKey)),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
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
                          when: r != null && !sent,
                          follows: true,
                          onTap: onSend,
                          child: GuidePulse(
                            active: r != null && !sent,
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

/// Asks which kind of report the AI app should write: the ones used last,
/// then all of them by trade. [prompt] gives the instructions to look at.
/// Null when closed.
Future<AiReport?> pickAiReport(
  BuildContext context, {
  required String Function(AiReport) prompt,
}) => showDialog<AiReport>(
  context: context,
  builder: (_) => _AiReportDialog(prompt),
);

class _AiReportDialog extends StatefulWidget {
  const _AiReportDialog(this.prompt);
  final String Function(AiReport) prompt;

  @override
  State<_AiReportDialog> createState() => _AiReportDialogState();
}

class _AiReportDialogState extends State<_AiReportDialog> {
  /// Null shows every group.
  AiGroup? _group;

  Future<void> _look(AiReport r) async {
    final use = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t(r.nameKey)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(child: SelectableText(widget.prompt(r))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('ai_use')),
          ),
        ],
      ),
    );
    if (use == true && mounted) Navigator.pop(context, r);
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
      return ListTile(
        key: ValueKey('${again ? 'ai_again' : 'ai'}_${r.id}'),
        contentPadding: const EdgeInsets.only(left: 24, right: 12),
        leading: Icon(
          r.id == customReportId ? Icons.edit_note : _groupIcons[r.group],
          color: theme.colorScheme.primary,
        ),
        title: Text(t(r.nameKey)),
        subtitle: outline == null
            ? null
            : Text(outline, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          tooltip: t('ai_see'),
          icon: const Icon(Icons.visibility_outlined),
          onPressed: () => _look(r),
        ),
        onTap: () => Navigator.pop(context, r),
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
      title: Text(t('ai_pick_title')),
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
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
      ],
    );
  }
}

/// Asks which of the AI apps on this phone gets the meeting. The answer
/// has an empty id for "another app" (the system's share sheet); null when
/// closed.
Future<AiApp?> pickAiApp(BuildContext context, List<AiApp> apps) =>
    showDialog<AiApp>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('chat_app_pick')),
        children: [
          for (final a in [...apps, (id: '', name: t('ai_other_app'))])
            SimpleDialogOption(
              key: ValueKey('ai_app_${a.id}'),
              onPressed: () => Navigator.pop(c, a),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  a.id.isEmpty ? Icons.more_horiz : Icons.auto_awesome_outlined,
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
        ],
      ),
    );
