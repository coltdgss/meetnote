import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';
import '../services/account.dart';
import '../services/ui_languages.dart';
import '../settings.dart';

/// Under the choice of the app's language: ask for one that is missing, and
/// report a wrong translation. Commercial edition only, which has a server
/// to send them to.
class UiLanguageLinks extends StatelessWidget {
  const UiLanguageLinks({super.key});

  @override
  Widget build(BuildContext context) {
    if (!isPlayEdition) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            key: const ValueKey('ulr_button'),
            icon: const Icon(Icons.add_circle_outline, size: 18),
            label: Text(t('ulr_button')),
            onPressed: () => _open(context, const _RequestSheet()),
          ),
          TextButton.icon(
            key: const ValueKey('trw_button'),
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: Text(t('trw_button')),
            onPressed: () => _open(context, const _WrongSheet()),
          ),
        ],
      ),
    );
  }
}

Future<void> _open(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => sheet,
    );

/// The frame both sheets share, above the keyboard.
class _Frame extends StatelessWidget {
  const _Frame({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class _Thanks extends StatelessWidget {
  const _Thanks(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SelectableText(text),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ),
    ],
  );
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: FilledButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.send_outlined),
      label: Text(label),
    ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t('air_failed'),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

/// Picks the missing language, the phone's own already chosen, and sends
/// nothing but that.
class _RequestSheet extends StatefulWidget {
  const _RequestSheet();

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  late final String? _own = missingLanguage(phoneLocale);
  late String? _picked = _own;
  String _find = '';
  bool _busy = false;
  bool _failed = false;
  bool _sent = false;

  List<String> get _shown {
    final find = _find.trim().toLowerCase();
    return [
      ?_own,
      for (final c in requestableLanguages.keys)
        if (c != _own && !languageCodes.contains(c)) c,
    ].where((c) {
      return requestableLanguages[c]!.toLowerCase().contains(find) ||
          requestableEnglish[c]!.toLowerCase().contains(find);
    }).toList();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final ok = await sendLanguageRequest(_picked!);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = ok;
      _failed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return _Frame(
        title: t('ulr_title'),
        children: [
          _Thanks(
            t('ulr_thanks').replaceAll('{x}', requestableLanguages[_picked]!),
          ),
        ],
      );
    }
    final shown = _shown;
    return _Frame(
      title: t('ulr_title'),
      children: [
        TextField(
          key: const ValueKey('ulr_search'),
          onChanged: (v) => setState(() => _find = v),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: t('ulr_search'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(t('ulr_none')),
                  )
                : Material(
                    type: MaterialType.transparency,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final c = shown[i];
                        return ListTile(
                          key: ValueKey('ulr_$c'),
                          contentPadding: EdgeInsets.zero,
                          selected: c == _picked,
                          title: Text(requestableLanguages[c]!),
                          trailing: c == _picked
                              ? const Icon(Icons.check)
                              : null,
                          onTap: _busy
                              ? null
                              : () => setState(() => _picked = c),
                        );
                      },
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Text(t('ulr_desc'), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        if (_failed) const _Failed(),
        _SendButton(
          label: t('ulr_send'),
          busy: _busy,
          onPressed: _picked == null ? null : _send,
        ),
      ],
    );
  }
}

/// Which text reads wrong and what it should say.
class _WrongSheet extends StatefulWidget {
  const _WrongSheet();

  @override
  State<_WrongSheet> createState() => _WrongSheetState();
}

class _WrongSheetState extends State<_WrongSheet> {
  final _text = TextEditingController();
  final _better = TextEditingController();
  bool _busy = false;
  bool _failed = false;
  String? _sent;

  @override
  void dispose() {
    _text.dispose();
    _better.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    String? id;
    try {
      id = await Account.instance.reportAi(
        reason: 'translation',
        place: Settings.instance.effectiveUiLang,
        text: _text.text,
        note: _better.text,
      );
    } catch (e) {
      debugPrint('translation report not sent: $e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = id;
      _failed = id == null;
    });
  }

  @override
  Widget build(BuildContext context) => _Frame(
    title: t('trw_title'),
    children: _sent != null
        ? [_Thanks(t('air_thanks').replaceAll('{id}', _sent!))]
        : [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    TextField(
                      key: const ValueKey('trw_text'),
                      controller: _text,
                      onChanged: (_) => setState(() {}),
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: t('trw_text'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('trw_better'),
                      controller: _better,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: t('trw_better'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t('trw_desc'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    if (_failed) const _Failed(),
                    _SendButton(
                      label: t('air_send'),
                      busy: _busy,
                      onPressed: _text.text.trim().isEmpty ? null : _send,
                    ),
                  ],
                ),
              ),
            ),
          ],
  );
}

/// Sends the request for display language [code]; whether it arrived.
Future<bool> sendLanguageRequest(String code) async {
  try {
    await Account.instance.requestLanguage(code);
    // Asked for: the question on the home screen has its answer.
    await _answered();
    return true;
  } catch (e) {
    debugPrint('language request not sent: $e');
    return false;
  }
}

const _askedKey = 'uiLangAsked';

Future<void> _answered() async =>
    (await SharedPreferences.getInstance()).setBool(_askedKey, true);

/// Asks once, on the home screen, whether the user wants the app in the
/// phone's language when it lacks it. Either answer ends it for good.
class MissingLanguageCard extends StatefulWidget {
  const MissingLanguageCard({super.key});

  @override
  State<MissingLanguageCard> createState() => _MissingLanguageCardState();
}

class _MissingLanguageCardState extends State<MissingLanguageCard> {
  bool _asked = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (isPlayEdition) _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() => _asked = p.getBool(_askedKey) ?? false);
  }

  Future<void> _yes(String code) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final ok = await sendLanguageRequest(code);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          t(ok ? 'ulr_thanks' : 'air_failed')
              .replaceAll('{x}', requestableLanguages[code]!),
        ),
      ),
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _asked = ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Settings.instance,
    builder: (context, _) {
      final code = _asked ? null : missingPhoneLanguage();
      if (code == null) return const SizedBox.shrink();
      return Card(
        key: const ValueKey('ulr_card'),
        margin: const EdgeInsets.symmetric(vertical: 4),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.translate,
                    size: 22,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      t('ulr_ask')
                          .replaceAll('{x}', requestableLanguages[code]!),
                    ),
                  ),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () {
                              setState(() => _asked = true);
                              _answered();
                            },
                      child: Text(t('ulr_ask_no')),
                    ),
                    FilledButton.tonal(
                      onPressed: _busy ? null : () => _yes(code),
                      child: Text(t('ulr_ask_yes')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
