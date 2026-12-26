/// The parts of live translation shown in more than one place: Google's
/// attribution, the notice, and the switch with its choices.
library;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../projects.dart';
import '../services/translator.dart';
import '../settings.dart';
import 'term_pairs_screen.dart';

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
/// interface's.
String translateReader(Settings s) =>
    languageOf(s.translateTo) != null ? s.translateTo : s.uiLang;

/// The language to translate into when the whole meeting is held in the
/// one the user reads: the other one of the user's usual mix.
String? translateOther(Settings s) {
  for (final l in mixParts(s.mixLang)) {
    if (l != translateReader(s)) return l;
  }
  return translateReader(s) == 'en' ? null : 'en';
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

/// Turns live translation on or off, and remembers it. Turning it on opens
/// the notice by itself until the user asks not to see it again.
Future<void> setLiveTranslate(BuildContext context, bool on) async {
  await Settings.instance.setBool('liveTranslate', on);
  if (on && Settings.instance.translateNotice && context.mounted) {
    await showTranslateNotice(context);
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
      title: Text(t('translate_ask_title'), style: text.titleLarge),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('translate_live_desc').replaceAll('{mb}', '$translateModelMb'),
          ),
          const SizedBox(height: 12),
          Text(t('translate_privacy')),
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
  const TranslateNoticeButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('translate_notice'),
    tooltip: t('translate_notice_title'),
    icon: const Icon(Icons.notifications_outlined),
    onPressed: () => showTranslateNotice(context),
  );
}

/// The notice, hanging from the notification button at the top right.
Future<void> showTranslateNotice(BuildContext context) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (_) => const _TranslateNotice(),
);

class _TranslateNotice extends StatefulWidget {
  const _TranslateNotice();

  @override
  State<_TranslateNotice> createState() => _TranslateNoticeState();
}

class _TranslateNoticeState extends State<_TranslateNotice> {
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
                    Text(t('translate_notice'), style: text.bodyMedium),
                    const SizedBox(height: 8),
                    Text(t('translate_privacy'), style: text.bodySmall),
                    const _GoogleDisclaimer(),
                    const GoogleAttribution(),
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
              child: FilledButton(
                key: const ValueKey('translate_notice_ok'),
                onPressed: () => Navigator.pop(context),
                child: Text(t('ok')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The switch with the language to read and the glossary: in Settings under
/// the language packs, and in the sheet opened while recording.
class TranslateSettings extends StatelessWidget {
  const TranslateSettings({super.key, this.project});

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
            title: Text('${t('translate_live')} ($googleAction)'),
            subtitle: Text(
              t('translate_live_desc').replaceAll('{mb}', '$translateModelMb'),
            ),
            value: s.liveTranslate,
            onChanged: (v) => setLiveTranslate(context, v),
          ),
          if (s.liveTranslate) ...[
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
          Align(
            alignment: Alignment.centerLeft,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: GoogleAttribution(),
            ),
          ),
        ],
      ),
    );
  }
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
