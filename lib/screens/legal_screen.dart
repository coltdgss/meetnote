import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../legal.dart';
import '../platform.dart';
import '../services/account.dart';
import '../services/improve.dart';
import '../settings.dart';
import 'consent_check.dart';
import 'improve_screen.dart';
import 'widgets.dart';

/// Number of commitments on the first-run screen (keys legal_ok_N).
const legalCommitments = 4;

/// Shown instead of the app until the user accepts the current terms of
/// use and privacy policy: on first launch, and again when [legalVersion]
/// goes up. Every commitment must be ticked; the version and the time of
/// acceptance are kept in [Settings].
class LegalAcceptScreen extends StatefulWidget {
  const LegalAcceptScreen({super.key});

  @override
  State<LegalAcceptScreen> createState() => _LegalAcceptScreenState();
}

class _LegalAcceptScreenState extends State<LegalAcceptScreen> {
  final _ticked = List.filled(legalCommitments, false);
  bool _saving = false;

  // Optional, and off until the user turns them on. Asked again with new
  // terms, they show what the user chose before.
  bool _words = Improve.instance.on;
  bool _counts = isPlayEdition && Account.instance.shareCounts;

  bool get _all => _ticked.every((v) => v);

  Future<void> _accept() async {
    setState(() => _saving = true);
    if (isPlayEdition) {
      await Improve.instance.setOn(_words);
      await Account.instance.setShareCounts(_counts);
    }
    await Settings.instance.acceptLegal(legalVersion);
  }

  Future<void> _decline() async {
    final quit = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('legal_decline_title')),
        content: Text(t('legal_decline_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('legal_back')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('legal_quit')),
          ),
        ],
      ),
    );
    if (quit != true) return;
    if (isAndroid) {
      await SystemNavigator.pop();
    } else {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final updated = s.legalAccepted > 0;
    return Scaffold(
      body: SafeArea(
        child: Readable(
          maxWidth: 720,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  children: [
                    Row(
                      children: [
                        const BrandMark(size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            Brand.name,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        _LangButton(onChanged: () => setState(() {})),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      t(updated ? 'legal_updated_title' : 'legal_welcome'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(t(updated ? 'legal_changed' : 'legal_intro_first')),
                    const SizedBox(height: 12),
                    _DocTile(
                      key: const ValueKey('legal_open_terms'),
                      icon: Icons.description_outlined,
                      label: t('legal_terms'),
                      doc: LegalDoc.terms,
                    ),
                    _DocTile(
                      key: const ValueKey('legal_open_privacy'),
                      icon: Icons.privacy_tip_outlined,
                      label: t('legal_privacy'),
                      doc: LegalDoc.privacy,
                    ),
                    const SizedBox(height: 12),
                    Text(t('legal_ok_head'), style: theme.textTheme.titleSmall),
                    const SizedBox(height: 4),
                    for (var i = 0; i < legalCommitments; i++)
                      CheckboxListTile(
                        key: ValueKey('legal_ok_$i'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _ticked[i],
                        onChanged: (v) =>
                            setState(() => _ticked[i] = v ?? false),
                        title: Text(t('legal_ok_${i + 1}')),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      t('legal_record_note').replaceAll('{v}', '$legalVersion'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (isPlayEdition) ...[
                      const SizedBox(height: 16),
                      ImproveOffer(
                        words: _words,
                        counts: _counts,
                        onWords: (v) => setState(() => _words = v),
                        onCounts: (v) => setState(() => _counts = v),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  overflowSpacing: 8,
                  children: [
                    TextButton(
                      key: const ValueKey('legal_decline'),
                      onPressed: _saving ? null : _decline,
                      child: Text(t('legal_decline')),
                    ),
                    FilledButton(
                      key: const ValueKey('legal_accept'),
                      onPressed: _all && !_saving ? _accept : null,
                      child: Text(t('legal_accept')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks the interface language right on the first screen, so the terms
/// can be read in the user's own language.
class _LangButton extends StatelessWidget {
  const _LangButton({required this.onChanged});
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final options = {'system': t('lang_system'), ...languageOptions};
    return PopupMenuButton<String>(
      key: const ValueKey('legal_lang'),
      tooltip: t('ui_lang'),
      initialValue: s.uiLang,
      onSelected: (v) async {
        await s.set('uiLang', v);
        onChanged();
      },
      itemBuilder: (_) => [
        for (final e in options.entries)
          PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.translate, size: 20),
            const SizedBox(width: 4),
            Text(options[s.uiLang] ?? s.uiLang),
          ],
        ),
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({
    super.key,
    required this.icon,
    required this.label,
    required this.doc,
  });

  final IconData icon;
  final String label;
  final LegalDoc doc;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openLegalDoc(context, doc),
    ),
  );
}

void openLegalDoc(BuildContext context, LegalDoc doc) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => LegalDocScreen(doc: doc)));

/// Shows the terms of use or the privacy policy in the interface language.
class LegalDocScreen extends StatelessWidget {
  const LegalDocScreen({super.key, required this.doc});

  final LegalDoc doc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lang = Settings.instance.effectiveUiLang;
    return Scaffold(
      appBar: AppBar(
        title: Text(t(doc == LegalDoc.terms ? 'legal_terms' : 'legal_privacy')),
      ),
      body: FutureBuilder<String>(
        future: rootBundle.loadString(doc.asset(lang)),
        builder: (context, snap) {
          final md = snap.data;
          if (md == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final blocks = parseLegal(md);
          return Readable(
            maxWidth: 760,
            child: SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  if (doc.asset(lang).endsWith('_en.md') && lang != 'en')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        t('legal_en_only'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  for (final b in blocks) _block(theme, b),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _block(ThemeData theme, LegalBlock b) => switch (b) {
    LegalTitle() => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(b.text, style: theme.textTheme.titleLarge),
    ),
    LegalHeading() => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(b.text, style: theme.textTheme.titleMedium),
    ),
    LegalBullet() => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  '),
          Expanded(child: Text.rich(_rich(b.text))),
        ],
      ),
    ),
    LegalParagraph() => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(_rich(b.text)),
    ),
  };

  /// **bold** spans.
  TextSpan _rich(String text) {
    final parts = text.split('**');
    return TextSpan(
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? const TextStyle(fontWeight: FontWeight.w600)
                : null,
          ),
      ],
    );
  }
}

/// Settings > About: the terms, the privacy policy, the guide to recording
/// lawfully, and which version the user accepted when.
class LegalCenterScreen extends StatelessWidget {
  const LegalCenterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final at = s.legalAcceptedAt;
    final when = at == null
        ? ''
        : '${at.year}-${_two(at.month)}-${_two(at.day)} '
              '${_two(at.hour)}:${_two(at.minute)}';
    return Scaffold(
      appBar: AppBar(title: Text(t('legal_center'))),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              key: const ValueKey('legal_center_terms'),
              leading: const Icon(Icons.description_outlined),
              title: Text(t('legal_terms')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openLegalDoc(context, LegalDoc.terms),
            ),
            ListTile(
              key: const ValueKey('legal_center_privacy'),
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(t('legal_privacy')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openLegalDoc(context, LegalDoc.privacy),
            ),
            ListTile(
              leading: const Icon(Icons.gavel_outlined),
              title: Text(t('legal_guide')),
              subtitle: Text(t('legal_guide_desc')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openLegalGuide(context),
            ),
            const ImproveTile(),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.verified_outlined),
              title: Text(t('legal_accepted')),
              subtitle: Text(
                t('legal_accepted_at')
                    .replaceAll('{v}', '${s.legalAccepted}')
                    .replaceAll('{t}', when),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                t('no_scraping'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
