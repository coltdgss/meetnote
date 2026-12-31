import 'package:material_ui/material_ui.dart';

import '../languages.dart';
import '../l10n.dart';
import '../services/local_speech.dart';
import '../services/translator.dart';
import '../settings.dart';
import 'meeting_lang_picker.dart' show meetingLangName;
import 'ready_tips.dart';
import 'translate_ui.dart';
import 'widgets.dart';

/// Names of the meeting languages a pack covers, in the picker's words
/// (the first [shown]), then how many more it knows.
String packLanguages(LocalPack p, {int shown = 8}) {
  final names = [
    for (final c in p.languages)
      if (c != 'auto') languageOf(c)?.native ?? c,
  ];
  final more = p.moreLanguages + (names.length - shown).clamp(0, 9999);
  return [
    ...names.take(shown),
    if (more > 0) t('pack_more').replaceAll('{n}', '$more'),
  ].join(', ');
}

/// Who a pack is for, in one line (speed and size trade-offs included).
String packFor(LocalPack p) => t(switch (p.kind) {
  LocalModelKind.transducer => 'pack_for_vi',
  LocalModelKind.senseVoice => 'pack_for_sensevoice',
  LocalModelKind.nemoTransducer => 'pack_for_parakeet',
  LocalModelKind.nemoCtc => 'pack_for_parakeet_ja',
  LocalModelKind.dolphin => 'pack_for_dolphin',
  LocalModelKind.omnilingual => 'pack_for_omni',
  LocalModelKind.cohereNano =>
    afterwardsOnly(p) ? 'pack_for_nano_phone' : 'pack_for_nano',
  LocalModelKind.whisper =>
    p.heavy ? 'pack_for_whisper_turbo' : 'pack_for_whisper_base',
});

/// Section title of [g].
String packGroupName(PackGroup g) => t('pack_group_${g.name}');

/// The languages the user meets in most: the default meeting language and
/// the one ticked for recordings, each a language or a mix.
List<String> usualMeetingLangs(Settings s) => [
  for (final l in {s.meetingLang, s.quickLang}) l,
];

/// Packs suggested for [langs]: for each, the installed pack that serves
/// it, or the light one to download. Each pack once, in [localPacks]
/// order, with the languages it is suggested for.
Map<LocalPack, List<String>> suggestedPacks(
  List<String> langs,
  Set<String> installed,
) {
  final out = <LocalPack, List<String>>{};
  for (final l in langs) {
    final p = localPackFor(l, installed);
    if (p != null) (out[p] ??= []).add(l);
  }
  return {
    for (final p in offeredPacks)
      if (out.containsKey(p)) p: out[p]!,
  };
}

/// Downloads and removes the on-device language packs. Downloads go on in
/// the background: leaving the screen does not stop them, and a toast
/// says when one is ready.
class LanguagePacksScreen extends StatefulWidget {
  const LanguagePacksScreen({super.key});

  @override
  State<LanguagePacksScreen> createState() => _LanguagePacksScreenState();
}

class _LanguagePacksScreenState extends State<LanguagePacksScreen> {
  final _packs = LocalPacks.instance;

  @override
  void initState() {
    super.initState();
    _packs.refresh();
  }

  /// Checks space and mobile data first; a toast says when it is ready
  /// (app-wide: the user may have left this screen meanwhile).
  Future<void> _download(LocalPack p) => guidedPackDownload(context, p);

  Future<void> _delete(LocalPack p) async {
    final ok = await confirmAction(
      context,
      t('pack_delete_confirm').replaceAll('{x}', p.name),
      action: t('delete'),
      destructive: true,
    );
    if (!ok) return;
    await RemovedPacks.set(p.id, removed: true);
    await _packs.delete(p);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = Settings.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(t('lang_packs')),
        actions: [
          if (TranslateEngine.instance.available)
            ListenableBuilder(
              listenable: s,
              builder: (_, _) => s.liveTranslate
                  ? const TranslateNoticeButton()
                  : const SizedBox.shrink(),
            ),
        ],
      ),
      body: Readable(
        child: ListenableBuilder(
          listenable: Listenable.merge([_packs, s]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(t('lang_packs_desc'), style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('live_local')),
                subtitle: Text(t('live_local_desc')),
                value: s.liveStt == 'local',
                onChanged: (v) => s.set('liveStt', v ? 'local' : 'off'),
              ),
              if (TranslateEngine.instance.available) const TranslateSettings(),
              ..._sections(s, theme),
              const SizedBox(height: 8),
              _whyOwnPacks(theme),
            ],
          ),
        ),
      ),
    );
  }

  /// "For you" first (packs for the usual meeting languages), then every
  /// other pack under its region.
  List<Widget> _sections(Settings s, ThemeData theme) {
    final langs = usualMeetingLangs(s);
    final suggested = {
      // Where it fits, the most accurate one comes first. It is large, so
      // only a PC gets a tip about it as well.
      for (final p in offeredPacks)
        if (p.demanding && langs.any(p.covers)) p: [...langs.where(p.covers)],
      ...suggestedPacks(langs, _packs.installed),
    };
    Widget header(String title, [String? sub]) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (sub != null) Text(sub, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    return [
      if (suggested.isNotEmpty) ...[
        header(t('pack_group_suggest'), t('pack_group_suggest_desc')),
        for (final e in suggested.entries)
          _card(e.key, theme, forLangs: e.value),
      ],
      for (final g in PackGroup.values)
        if (offeredPacks.any(
          (p) => p.group == g && !suggested.containsKey(p),
        )) ...[
          header(packGroupName(g)),
          for (final p in offeredPacks)
            if (p.group == g && !suggested.containsKey(p)) _card(p, theme),
        ],
    ];
  }

  /// Why the app brings its own packs instead of the phone's.
  Widget _whyOwnPacks(ThemeData theme) => Card(
    child: ExpansionTile(
      shape: const Border(),
      leading: const Icon(Icons.help_outline),
      title: Text(t('pack_why_title'), style: theme.textTheme.bodyMedium),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [Text(t('pack_why_body'), style: theme.textTheme.bodySmall)],
    ),
  );

  Widget _card(
    LocalPack p,
    ThemeData theme, {
    List<String> forLangs = const [],
  }) {
    final ready = _packs.installed.contains(p.id);
    final progress = _packs.downloading[p.id];
    final error = _packs.errors[p.id];
    final mb = (p.downloadBytes / 1e6).round();
    final kept = _packs.partial[p.id] ?? 0;
    final left = ((p.downloadBytes - kept) / 1e6).ceil();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  ready ? Icons.offline_pin : Icons.download_for_offline,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(p.name, style: theme.textTheme.titleSmall),
                ),
                if (progress != null)
                  TextButton(
                    onPressed: () => _packs.cancel(p.id),
                    child: Text(t('cancel')),
                  )
                else if (ready)
                  IconButton(
                    tooltip: t('delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(p),
                  )
                else
                  FilledButton.tonal(
                    onPressed: () => _download(p),
                    child: Text(
                      kept > 0
                          ? t('pack_resume').replaceAll('{mb}', '$left')
                          : t('pack_download').replaceAll('{mb}', '$mb'),
                    ),
                  ),
              ],
            ),
            if (forLangs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  t('pack_suggest_for').replaceAll(
                    '{x}',
                    forLangs.map(meetingLangName).join(' · '),
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Text(packFor(p), style: theme.textTheme.bodyMedium),
            const SizedBox(height: 2),
            Text(
              t('pack_langs').replaceAll('{x}', packLanguages(p)),
              style: theme.textTheme.bodySmall,
            ),
            if (ready)
              Text(
                t('pack_ready').replaceAll('{mb}', '${p.diskMb}'),
                style: theme.textTheme.bodySmall,
              ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: LinearProgressIndicator(
                  value: progress >= .97 ? null : progress,
                ),
              ),
            if (_packs.reconnecting.contains(p.id))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  t('pack_reconnecting'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ErrorNote(error),
              ),
          ],
        ),
      ),
    );
  }
}
