/// The parts of live translation shown in more than one place: Google's
/// attribution, the notice, and the switch with its choices.
library;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../legal.dart';
import '../platform.dart';
import '../projects.dart';
import '../services/live_translate.dart';
import '../services/translate_packs.dart';
import '../services/translator.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'term_pairs_screen.dart';
import 'spotlight.dart';
import 'widgets.dart' show confirmAction;

/// What Google's badge says. It is shown next to every translation, as Google
/// asks (docs.cloud.google.com/translate/attribution).
const googleAttribution = 'powered by Google Translate';

/// How Google wants what starts a translation in an app to be labelled.
const googleAction = 'Translate with Google';

/// Google's own disclaimer, in its words.
const googleDisclaimer =
    'THIS SERVICE MAY CONTAIN TRANSLATIONS POWERED BY GOOGLE. GOOGLE '
    'DISCLAIMS ALL WARRANTIES RELATED TO THE TRANSLATIONS, EXPRESS OR '
    'IMPLIED, INCLUDING ANY WARRANTIES OF ACCURACY, RELIABILITY, AND ANY '
    'IMPLIED WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE '
    'AND NONINFRINGEMENT.';

/// The language translations are made into: the one chosen, else the
/// interface's (English when nothing can be translated into that one). Always
/// a language that can be translated, never "as the phone".
String translateReader(Settings s) => [
  s.translateTo,
  s.effectiveUiLang,
].firstWhere((l) => languageOf(l) != null, orElse: () => 'en');

/// The language to translate into when the whole meeting is held in the
/// one the user reads: the other one of the user's usual mix.
String? translateOther(Settings s) {
  for (final l in mixParts(s.mixLang)) {
    if (l != translateReader(s)) return l;
  }
  return translateReader(s) == 'en' ? null : 'en';
}

/// Languages spoken in a meeting set to [lang]; with auto-detect, the user's
/// usual ones.
List<String> translateSpoken(String lang) {
  final known = spokenParts(lang);
  return known.isNotEmpty ? known : mixParts(Settings.instance.mixLang);
}

/// Packs translation needs in a meeting set to [lang].
List<String> translateNeeds(String lang) {
  final s = Settings.instance;
  return neededPacks(
    translateSpoken(lang),
    translateReader(s),
    translateOther(s),
  );
}

/// What the packs of [langs] take to download, in MB.
String _mb(List<String> langs) =>
    '${TranslateEngine.instance.packMb(langs.length)}';

/// The text [key], or the one for a PC or an online AI when that translates.
String _t(String key) {
  final e = TranslateEngine.instance;
  return t(
    e.byGoogle
        ? key
        : e.byAi && _aiTexts.contains(key)
        ? '$key${e.streams ? '_live' : '_ai'}'
        : '${key}_pc',
  );
}

const _aiTexts = {'translate_live_desc', 'translate_privacy'};

/// What the button that starts a translation is called.
String get translateAction =>
    TranslateEngine.instance.byGoogle ? googleAction : t('translate_live');

String _names(List<String> langs) =>
    langs.map((l) => languageOf(l)?.native ?? l).join(', ');

/// Downloads the packs of [langs], after asking when that would use mobile
/// data.
Future<void> getTranslatePacks(BuildContext context, List<String> langs) async {
  var net = const <ConnectivityResult>[];
  if (isAndroid) {
    try {
      net = await Connectivity().checkConnectivity();
    } catch (_) {}
  }
  if (net.contains(ConnectivityResult.mobile) &&
      !net.contains(ConnectivityResult.wifi)) {
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('tip_data_title')),
        content: Text('${_names(langs)}: ${_mb(langs)} MB'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(t('tip_later')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(t('tip_download_now')),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  await TranslatePacks.instance.get(langs);
}

/// Google's badge, a link to Google Translate.
class GoogleAttribution extends StatelessWidget {
  const GoogleAttribution({super.key});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => launchUrl(
      Uri.parse('https://translate.google.com'),
      mode: LaunchMode.externalApplication,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Image.asset(
        'assets/google/translate-'
        '${Theme.of(context).brightness == Brightness.dark ? 'white' : 'color'}'
        '.png',
        height: 16,
        semanticLabel: googleAttribution,
      ),
    ),
  );
}

/// Whose translation it is, shown next to it: Google's badge, or the model
/// on the PC. [byPc] is about a finished meeting; null: what translates here.
class TranslateCredit extends StatelessWidget {
  const TranslateCredit({
    super.key,
    this.byPc,
    this.byAi,
    this.byDeviceToo = false,
  });

  /// The device translated some of it, while there was no network.
  final bool byDeviceToo;
  final bool? byPc;
  final bool? byAi;

  @override
  Widget build(BuildContext context) =>
      byDeviceToo && (byAi ?? TranslateEngine.instance.byAi)
      ? Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const TranslateCredit(byAi: true),
            TranslateCredit(byAi: false, byPc: TranslateEngine.device.onThisPc),
          ],
        )
      : byAi ?? TranslateEngine.instance.byAi
      ? Text(
          t('translate_by_ai'),
          style: Theme.of(context).textTheme.labelMedium,
        )
      : byPc ?? TranslateEngine.instance.onThisPc
      ? Text(
          t('translate_by_pc'),
          style: Theme.of(context).textTheme.labelMedium,
        )
      : const GoogleAttribution();
}

/// Turns live translation on or off, and remembers it. Turning it on opens
/// the notice by itself until the user asks not to see it again. [lang] is
/// the language of the meeting going on, if any.
Future<void> setLiveTranslate(
  BuildContext context,
  bool on, {
  String? lang,
}) async {
  await Settings.instance.setBool('liveTranslate', on);
  if (on && Settings.instance.translateNotice && context.mounted) {
    await showTranslateNotice(context, lang: lang);
  }
}

/// Asks once, before the first recording of the commercial edition, whether
/// to translate live. It stays off unless the user turns it on here: from
/// then on Google ML Kit sends Google technical data, and in some countries
/// that needs a real choice. Leaving the question counts as "off".
Future<void> askLiveTranslate(BuildContext context) async {
  final s = Settings.instance;
  if (!isPlayEdition || s.translateAsked) return;
  if (!TranslateEngine.instance.available) return;
  final on = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _TranslateQuestion(),
  );
  // The question says what the notice does.
  if (on == true) await s.setBool('translateNoticeSeen', true);
  await s.setBool('liveTranslate', on == true);
}

class _TranslateQuestion extends StatelessWidget {
  const _TranslateQuestion();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // The same look for both answers: neither is the expected one.
    Widget answer(String key, bool on) => FilledButton.tonal(
      key: ValueKey(key),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: () => Navigator.pop(context, on),
      child: Text(t(key), textAlign: TextAlign.center),
    );
    return AlertDialog(
      scrollable: true,
      title: Text(
        t(
          TranslateEngine.instance.streams
              ? 'translate_ask_title_live'
              : 'translate_ask_title',
        ),
        style: text.titleLarge,
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t('translate_live_desc').replaceAll('{mb}', '$translateModelMb'),
          ),
          const SizedBox(height: 12),
          Text(_t('translate_privacy')),
          const SizedBox(height: 12),
          Text(t('translate_notice'), style: text.bodySmall),
          const _GoogleDisclaimer(),
          const GoogleAttribution(),
          const SizedBox(height: 8),
          Text(t('translate_ask_later'), style: text.bodySmall),
        ],
      ),
      // Outside the text that scrolls: both answers are always in sight.
      actions: [
        Row(
          children: [
            Expanded(child: answer('translate_ask_off', false)),
            const SizedBox(width: 12),
            Expanded(child: answer('translate_ask_on', true)),
          ],
        ),
      ],
    );
  }
}

/// Google's disclaimer, folded away.
class _GoogleDisclaimer extends StatelessWidget {
  const _GoogleDisclaimer();

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return ExpansionTile(
      shape: const Border(),
      tilePadding: EdgeInsets.zero,
      title: Text(t('translate_google_text'), style: small),
      children: [Text(googleDisclaimer, style: small)],
    );
  }
}

/// The notification button of live translation: opens its notice again.
class TranslateNoticeButton extends StatelessWidget {
  const TranslateNoticeButton({super.key, this.lang});
  final String? lang;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('translate_notice'),
    tooltip: t('translate_notice_title'),
    icon: const Icon(Icons.notifications_outlined),
    onPressed: () => showTranslateNotice(context, lang: lang),
  );
}

/// The notice, hanging from the notification button at the top right. It also
/// offers the packs a meeting in [lang] (else the usual one) still needs.
Future<void> showTranslateNotice(BuildContext context, {String? lang}) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black26,
    builder: (_) => _TranslateNotice(lang ?? usualTranslateLang(), context),
  );
  if (!Settings.instance.translateNoticeSeen) {
    await Settings.instance.setBool('translateNoticeSeen', true);
  }
}

/// The language the next recording is set to.
String usualTranslateLang() {
  final s = Settings.instance;
  return s.quickLang.isEmpty ? s.meetingLang : s.quickLang;
}

class _TranslateNotice extends StatefulWidget {
  const _TranslateNotice(this.lang, this.below);
  final String lang;

  /// The screen the notice opened over.
  final BuildContext below;

  @override
  State<_TranslateNotice> createState() => _TranslateNoticeState();
}

class _TranslateNoticeState extends State<_TranslateNotice> {
  final _packs = TranslatePacks.instance;

  @override
  void initState() {
    super.initState();
    // ML Kit reports its use to Google: not asked before this is read.
    if (legalAccepted() && Settings.instance.translateNoticeSeen) {
      _packs.refresh();
    }
  }

  late bool _hide = !Settings.instance.translateNotice;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      alignment: Alignment.topRight,
      insetPadding: const EdgeInsets.fromLTRB(24, kToolbarHeight + 4, 12, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t('translate_notice_title'), style: text.titleMedium),
                    const SizedBox(height: 8),
                    Text(_t('translate_notice'), style: text.bodyMedium),
                    const SizedBox(height: 8),
                    Text(_t('translate_privacy'), style: text.bodySmall),
                    if (TranslateEngine.instance.byGoogle) ...[
                      const _GoogleDisclaimer(),
                      const GoogleAttribution(),
                    ],
                  ],
                ),
              ),
            ),
            CheckboxListTile(
              key: const ValueKey('translate_notice_hide'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(t('dont_show_again'), style: text.bodyMedium),
              value: _hide,
              onChanged: (v) {
                setState(() => _hide = v ?? false);
                Settings.instance.setBool('translateNotice', !_hide);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: ListenableBuilder(
                listenable: _packs,
                builder: (context, _) {
                  final sure =
                      _packs.known || !Settings.instance.translateNoticeSeen;
                  final missing = sure && _packs.loading == null
                      ? _packs.missing(translateNeeds(widget.lang))
                      : const <String>[];
                  final close = Text(t(missing.isEmpty ? 'ok' : 'tip_later'));
                  void leave() => Navigator.pop(context);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (missing.isNotEmpty) ...[
                        Text(
                          _t('translate_pack_need')
                              .replaceAll('{x}', _names(missing)),
                          style: text.bodyMedium,
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          key: const ValueKey('translate_notice_get'),
                          onPressed: () {
                            leave();
                            // The screen below asks about mobile data.
                            getTranslatePacks(widget.below, missing);
                          },
                          child: Text(
                            t('translate_pack_get')
                                .replaceAll('{mb}', _mb(missing)),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('translate_notice_ok'),
                          onPressed: leave,
                          child: close,
                        ),
                      ] else
                        FilledButton(
                          key: const ValueKey('translate_notice_ok'),
                          onPressed: leave,
                          child: close,
                        ),
                      if (Settings.instance.liveTranslate)
                        TextButton(
                          key: const ValueKey('translate_notice_off'),
                          onPressed: () {
                            Settings.instance.setBool('liveTranslate', false);
                            leave();
                          },
                          child: Text(t('translate_off')),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Offers the packs that translating a meeting in [lang] needs and the phone
/// does not have, with their size; shows them coming. Nothing when all is
/// there or translation is off. [onLater] puts it off.
class TranslatePackCard extends StatefulWidget {
  const TranslatePackCard({super.key, required this.lang, this.onLater});
  final String lang;
  final VoidCallback? onLater;

  @override
  State<TranslatePackCard> createState() => _TranslatePackCardState();
}

class _TranslatePackCardState extends State<TranslatePackCard> {
  final _packs = TranslatePacks.instance;

  @override
  void initState() {
    super.initState();
    // Google is not involved before the notice has been read.
    if (legalAccepted() && Settings.instance.translateNoticeSeen) {
      _packs.refresh();
    }
  }

  Future<void> _get(List<String> langs) async {
    if (!Settings.instance.translateNoticeSeen) {
      // The notice has the same button.
      return showTranslateNotice(context, lang: widget.lang);
    }
    await getTranslatePacks(context, langs);
  }

  /// How far the download is, where the engine can tell, with a way out:
  /// a gigabyte takes a while.
  Widget _progress() {
    final known = _packs.progress;
    if (known == null) return const LinearProgressIndicator();
    return ValueListenableBuilder(
      valueListenable: known,
      builder: (context, at, _) => Row(
        spacing: 12,
        children: [
          Expanded(
            // Full, the file is still being checked.
            child: LinearProgressIndicator(
              value: at == null || at >= 1 ? null : at,
            ),
          ),
          if (at != null) Text('${(at * 100).floor()}%'),
          TextButton(
            key: const ValueKey('translate_pack_cancel'),
            onPressed: _packs.cancel,
            child: Text(t('cancel')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_packs, Settings.instance]),
    builder: (context, _) {
      final s = Settings.instance;
      if (!TranslateEngine.instance.available ||
          !legalAccepted(s) ||
          !s.liveTranslate) {
        return const SizedBox.shrink();
      }
      final missing = _packs.missing(translateNeeds(widget.lang));
      // Not looked yet: an offer now could be for nothing.
      if (missing.isEmpty || (s.translateNoticeSeen && !_packs.known)) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final loading = _packs.loading;
      final failed = missing.where(_packs.failed.contains).toList();
      return Card(
        key: const ValueKey('translate_pack_card'),
        color: scheme.secondaryContainer,
        margin: const EdgeInsets.symmetric(vertical: 4),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 10,
                children: [
                  Icon(Icons.translate, color: scheme.primary),
                  Expanded(
                    child: Text(
                      loading != null
                          ? _t('translate_getting')
                                .replaceAll('{x}', _names([loading]))
                                .replaceAll('{mb}', _mb([loading]))
                          : failed.isNotEmpty
                          ? _t('translate_no_model')
                                .replaceAll('{x}', _names(failed))
                          : _t('translate_pack_need')
                                .replaceAll('{x}', _names(missing)),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (loading != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 12, 6, 8),
                  child: _progress(),
                )
              else
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  children: [
                    if (widget.onLater != null)
                      TextButton(
                        onPressed: widget.onLater,
                        child: Text(t('tip_later')),
                      ),
                    Spotlight(
                      id: 'translate',
                      text: t('spot_translate'),
                      onTap: () => _get(missing),
                      child: FilledButton(
                        key: const ValueKey('translate_pack_get'),
                        onPressed: () => _get(missing),
                        child: Text(
                          t('translate_pack_get')
                              .replaceAll('{mb}', _mb(missing)),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// [TranslatePackCard] outside a recording: "Later" hides it for a day, and
/// it goes with the other tips when those are off.
class TranslatePackTip extends StatefulWidget {
  const TranslatePackTip({super.key, this.lang});

  /// Null: what the next recording is set to.
  final String? lang;

  @override
  State<TranslatePackTip> createState() => _TranslatePackTipState();
}

class _TranslatePackTipState extends State<TranslatePackTip> {
  static const _key = 'tipHide_translate';

  /// Hidden until it is known whether it was put off.
  bool _hidden = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final at = p.getInt(_key) ?? 0;
      final ago = DateTime.now().millisecondsSinceEpoch - at;
      if (mounted) {
        setState(() => _hidden = ago < const Duration(days: 1).inMilliseconds);
      }
    });
  }

  Future<void> _later() async {
    setState(() => _hidden = true);
    final p = await SharedPreferences.getInstance();
    await p.setInt(_key, DateTime.now().millisecondsSinceEpoch);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Settings.instance,
    builder: (_, _) => _hidden || !Settings.instance.readyTips
        ? const SizedBox.shrink()
        : TranslatePackCard(
            lang: widget.lang ?? usualTranslateLang(),
            onLater: _later,
          ),
  );
}

/// The switch with the language to read and the glossary: in Settings under
/// the language packs, and in the sheet opened while recording.
class TranslateSettings extends StatelessWidget {
  const TranslateSettings({super.key, this.project, this.lang});

  /// Language of the meeting being recorded; null: of the usual one.
  final String? lang;

  /// Project of the meeting being recorded: its glossary opens first.
  final String? project;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const ValueKey('translate_switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              TranslateEngine.instance.byGoogle
                  ? '${t('translate_live')} ($googleAction)'
                  : t('translate_live'),
            ),
            subtitle: Text(
              _t('translate_live_desc').replaceAll('{mb}', _mb(const [''])),
            ),
            value: s.liveTranslate,
            onChanged: (v) => setLiveTranslate(context, v, lang: lang),
          ),
          if (s.liveTranslate) ...[
            const _TranslateBy(),
            TranslatePackCard(lang: lang ?? usualTranslateLang()),
            const _InstalledPack(),
            ListTile(
              key: const ValueKey('translate_to'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.language),
              title: Text(
                '${t('translate_to')}: '
                '${languageOf(translateReader(s))!.native}',
              ),
              subtitle: Text(t('translate_to_desc')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final v = await _pickReader(context, translateReader(s));
                if (v != null) await s.set('translateTo', v);
              },
            ),
            ListTile(
              key: const ValueKey('translate_terms'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(t('term_pairs')),
              subtitle: Text(t('term_pairs_desc')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TermPairsScreen(
                    project: project ?? ProjectStore.instance.current,
                  ),
                ),
              ),
            ),
          ],
          const Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: TranslateCredit(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who translates: the device or, on the paid plan with a key, the analysis
/// AI. What it costs and where the words go is said before it is chosen.
class _TranslateBy extends StatelessWidget {
  const _TranslateBy();

  // Listens itself: a const widget is not built again with its parent.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Settings.instance,
    builder: (_, _) => _choices(),
  );

  Widget _choices() {
    final s = Settings.instance;
    // The plan decides who translates.
    if (s.isFree || isPlayEdition) return const SizedBox.shrink();
    final canStream = s.liveStt == 'soniox' && s.hasKey(ApiKey.soniox);
    final canAsk = s.llmChain.isNotEmpty;
    if (!canStream && !canAsk) return const SizedBox.shrink();
    final p = s.effectiveLlm;
    final cost = translateCostPerHour(p, s.fastModelFor(p));
    return RadioGroup<String>(
      // What really translates, also when a key is gone since.
      groupValue: s.translatesWhileHearing
          ? 'live'
          : s.translatesByAi
          ? 'ai'
          : 'device',
      onChanged: (v) => s.set('translateBy', v ?? 'device'),
      child: Column(
        children: [
          RadioListTile(
            key: const ValueKey('translate_by_device'),
            contentPadding: EdgeInsets.zero,
            value: 'device',
            title: Text(t('translate_by_device')),
            subtitle: Text(t('translate_by_device_desc')),
          ),
          RadioListTile(
            key: const ValueKey('translate_by_live'),
            contentPadding: EdgeInsets.zero,
            value: 'live',
            enabled: canStream,
            title: Text(t('translate_by_live_pick')),
            subtitle: Text(t('translate_by_live_desc')),
          ),
          if (canAsk)
            RadioListTile(
              key: const ValueKey('translate_by_ai'),
              contentPadding: EdgeInsets.zero,
              value: 'ai',
              title: Text(
                t('translate_by_ai_pick').replaceAll('{p}', providerLabel(p)),
              ),
              subtitle: Text(
                t('translate_by_ai_desc')
                    .replaceAll('{p}', providerLabel(p))
                    .replaceAll('{cost}', '\$${cost.toStringAsFixed(2)}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// The one pack of a PC, once it is there: how much it takes, and a way to
/// get the room back.
class _InstalledPack extends StatelessWidget {
  const _InstalledPack();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TranslatePacks.instance,
    builder: (context, _) {
      final packs = TranslatePacks.instance;
      if (!TranslateEngine.instance.onePack ||
          !packs.known ||
          !packs.has('vi')) {
        return const SizedBox.shrink();
      }
      return ListTile(
        key: const ValueKey('translate_pack_here'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.offline_pin),
        title: Text(t('translate_pack_here')),
        subtitle: Text(t('pack_ready').replaceAll('{mb}', _mb(const ['']))),
        trailing: IconButton(
          tooltip: t('delete'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final ok = await confirmAction(
              context,
              t('pack_delete_confirm')
                  .replaceAll('{x}', t('translate_pack_here')),
              action: t('delete'),
              destructive: true,
            );
            if (ok) await packs.removeAll();
          },
        ),
      );
    },
  );
}

Future<String?> _pickReader(BuildContext context, String current) =>
    showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('translate_to')),
        children: [
          for (final l in meetingLanguages)
            ListTile(
              title: Text(l.native),
              trailing: l.code == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, l.code),
            ),
        ],
      ),
    );
