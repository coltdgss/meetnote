part of '../settings_screen.dart';

/// One list the app learned, with an editor (one item per line).
class _LearnedTile extends StatelessWidget {
  const _LearnedTile({
    required this.icon,
    required this.title,
    required this.items,
    required this.help,
    required this.onSave,
  });
  final IconData icon;
  final String title;
  final List<String> items;
  final String help;
  final Future<void> Function(String) onSave;

  Future<void> _edit(BuildContext context) async {
    final c = TextEditingController(text: items.join('\n'));
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: c,
            maxLines: 12,
            minLines: 6,
            decoration: InputDecoration(
              helperText: help,
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(t('clear_all')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    disposeAfterDialog(c);
    if (result == null) return;
    // Clearing a whole list someone built up over time asks once more.
    if (result.isEmpty && items.isNotEmpty) {
      if (!context.mounted) return;
      final ok = await confirmAction(
        context,
        t('clear_all_confirm'),
        action: t('clear_all'),
        destructive: true,
      );
      if (!ok) return;
    }
    await onSave(result);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text('$title (${items.length})'),
    subtitle: items.isEmpty
        ? null
        : Text(
            items.take(6).join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => _edit(context),
  );
}

/// Turns the calendar link on (asking for access) or off.
Future<void> _setCalendarLink(BuildContext context, bool on) async {
  final s = Settings.instance;
  final messenger = ScaffoldMessenger.of(context);
  if (!on) {
    await s.setBool('calendarLink', false);
    await CalendarService.instance.disconnect();
    return;
  }
  String? problem;
  try {
    if (!await CalendarService.instance.connect()) problem = 'calendar_denied';
  } on DesktopAuthException catch (e) {
    problem = switch (e.code) {
      'not_setup' => 'calendar_not_setup',
      'canceled' => 'calendar_denied',
      _ => 'calendar_failed',
    };
  } catch (e) {
    debugPrint('calendar connect failed: $e');
    problem = 'calendar_failed';
  }
  if (problem != null) {
    messenger.showSnackBar(SnackBar(content: Text(t(problem))));
    return;
  }
  await s.setBool('calendarLink', true);
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      // Long labels must shrink on narrow screens instead of overflowing.
      isExpanded: true,
      initialValue: options.containsKey(value) ? value : options.keys.first,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 8,
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final e in options.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

class _KeyField extends StatefulWidget {
  const _KeyField({
    super.key,
    required this.label,
    required this.k,
    required this.url,
  });
  final String label;
  final ApiKey k;

  /// The provider's page where the user creates a key.
  final String url;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _c = TextEditingController(
    text: Settings.instance.key(widget.k) ?? '',
  );
  bool _hidden = true;
  bool _checking = false;

  bool get _changed =>
      _c.text.trim() != (Settings.instance.key(widget.k) ?? '');

  @override
  void dispose() {
    // Nothing is saved without the Save button.
    _c.dispose();
    super.dispose();
  }

  /// Saves what was typed, only when the user presses Save. Clearing a
  /// saved key asks first.
  Future<void> _save() async {
    if (!_changed) return;
    final had = Settings.instance.hasKey(widget.k);
    if (_c.text.trim().isEmpty && had) {
      final ok = await confirmAction(
        context,
        t('key_remove_confirm').replaceAll('{x}', widget.label),
        action: t('delete'),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await Settings.instance.setKey(widget.k, _c.text);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${widget.label}: ${t('key_saved')}')),
    );
  }

  void _revert() =>
      setState(() => _c.text = Settings.instance.key(widget.k) ?? '');

  /// Checks the key in the box, saved or not; saving stays the user's choice.
  Future<void> _check() async {
    final key = _c.text.trim();
    if (key.isEmpty || !mounted) return;
    setState(() => _checking = true);
    String msg;
    try {
      await checkApiKey(widget.k, key).timeout(const Duration(seconds: 20));
      msg = '${widget.label}: ${t('key_ok')}';
      if (_changed) msg += ' ${t('key_ok_unsaved')}';
    } catch (e) {
      msg = '${widget.label}: ${sayError(e)}';
    }
    if (!mounted) return;
    setState(() => _checking = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 8)),
      );
  }

  Future<void> _openKeyPage() async {
    final ok = await launchUrl(
      Uri.parse(widget.url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(widget.url)));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(),
        if (_changed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t('key_unsaved'),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
                TextButton(onPressed: _revert, child: Text(t('cancel'))),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: Text(t('save')),
                ),
              ],
            ),
          ),
        TextButton.icon(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          onPressed: _openKeyPage,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(t('key_get').replaceAll('{x}', widget.label)),
        ),
      ],
    ),
  );

  Widget _field() => TextField(
    controller: _c,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(
      labelText: widget.label,
      border: const OutlineInputBorder(),
      prefixIcon: Icon(
        Settings.instance.hasKey(widget.k)
            ? Icons.check_circle
            : Icons.radio_button_unchecked,
      ),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_c.text.trim().isNotEmpty)
            _checking
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: t('key_check'),
                    icon: const Icon(Icons.wifi_protected_setup),
                    onPressed: _check,
                  ),
          IconButton(
            icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ],
      ),
    ),
  );
}

class _TextSetting extends StatefulWidget {
  const _TextSetting({
    required this.label,
    required this.name,
    required this.value,
    this.maxLines = 1,
    this.hint,
  });
  final String label;
  final String name;
  final String value;
  final int maxLines;
  final String? hint;

  @override
  State<_TextSetting> createState() => _TextSettingState();
}

class _TextSettingState extends State<_TextSetting> {
  late final _c = TextEditingController(text: widget.value);

  /// Typed since the last save: a value that changed elsewhere meanwhile
  /// (backup, sync) is not overwritten by the old text.
  bool _typed = false;

  @override
  void dispose() {
    // Android's back button is no tap outside: keep what was typed. After
    // this frame, since saving redraws the settings behind.
    final text = _c.text;
    if (_typed && text != widget.value) {
      Future.microtask(() => Settings.instance.set(widget.name, text));
    }
    _c.dispose();
    super.dispose();
  }

  void _save() {
    if (!_typed) return;
    _typed = false;
    if (_c.text != widget.value) Settings.instance.set(widget.name, _c.text);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _c,
      maxLines: widget.maxLines,
      autocorrect: false,
      onChanged: (_) => _typed = true,
      onSubmitted: (_) => _save(),
      onTapOutside: (_) => _save(),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        hintMaxLines: 6,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// A number typed by the user; empty saves null.
class _NumberSetting extends StatefulWidget {
  const _NumberSetting({
    super.key,
    required this.label,
    required this.value,
    required this.onSave,
    this.help,
    this.whole = false,
  });
  final String label;
  final double? value;
  final Future<void> Function(double?) onSave;
  final String? help;
  final bool whole;

  @override
  State<_NumberSetting> createState() => _NumberSettingState();
}

class _NumberSettingState extends State<_NumberSetting> {
  late final _c = TextEditingController(text: _text(widget.value));
  late String _saved = _c.text;

  String _text(double? v) {
    if (v == null) return '';
    if (widget.whole || v == v.roundToDouble()) return '${v.round()}';
    return v.toStringAsFixed(2);
  }

  @override
  void dispose() {
    // Left with Android's back button: keep what was typed.
    _save();
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final text = _c.text.trim().replaceAll(',', '.');
    if (text == _saved) return;
    _saved = text;
    final v = text.isEmpty ? null : double.tryParse(text);
    final onSave = widget.onSave;
    Future.microtask(() => onSave(v));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _c,
      keyboardType: TextInputType.numberWithOptions(decimal: !widget.whole),
      onSubmitted: (_) => _save(),
      onTapOutside: (_) => _save(),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.help,
        helperMaxLines: 3,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// Says that every recording takes both the microphone and the device's
/// sound, and where to pick one alone. Not a setting: that choice is made
/// again for each recording.
class _SoundSourceInfo extends StatelessWidget {
  const _SoundSourceInfo();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: SystemAudio.instance.supported(),
    builder: (context, snap) {
      final ok = snap.data;
      if (ok == null) return const SizedBox.shrink();
      final how = t('source_always_both')
          .replaceAll('{ask}', t('ask_before_record'))
          .replaceAll('{adv}', t('preset_advanced'));
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.graphic_eq),
        title: Text('${t('sound_source')}: ${t('source_${startSource(ok)}')}'),
        subtitle: Text(
          ok
              ? '$how\n${t('source_both_desc_${isAndroid ? 'android' : 'win'}')}'
              : t('source_unsupported'),
        ),
      );
    },
  );
}

/// Sign in to OpenRouter instead of making and pasting a key: the browser
/// opens, the user allows MeetNote, and the key comes back by itself. A
/// phone that lost the app in the meantime can paste the code instead.
class _OpenRouterConnect extends StatefulWidget {
  const _OpenRouterConnect();

  @override
  State<_OpenRouterConnect> createState() => _OpenRouterConnectState();
}

class _OpenRouterConnectState extends State<_OpenRouterConnect> {
  bool _busy = false;

  Future<void> _connect() async {
    final sign = OpenRouterSignIn();
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    var waiting = true;
    String? key;
    Object? error;
    setState(() => _busy = true);
    // Typed void: an error handler that hands back the error itself is
    // refused by Dart, and nothing after "await done" would run.
    final done = sign
        .signIn()
        .then<void>(
          (k) {
            key = k;
          },
          onError: (Object e) {
            error = e;
          },
        )
        .whenComplete(() {
          if (waiting) nav.pop('done');
        });
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(t('openrouter_connect')),
        content: Text(t('openrouter_waiting')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'cancel'),
            child: Text(t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'manual'),
            child: Text(t('openrouter_manual')),
          ),
        ],
      ),
    );
    waiting = false;
    if (choice != 'done') await sign.close();
    await done;
    if (choice == 'manual' && mounted) {
      await launchUrl(sign.manualUrl, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      final code = await _askCode();
      error = null;
      if (code != null && code.trim().isNotEmpty) {
        try {
          key = await sign.exchange(code);
        } catch (e) {
          error = e;
        }
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final k = key;
    if (k != null) {
      final s = Settings.instance;
      await s.setKey(ApiKey.openrouter, k);
      // Signing in is a choice to analyse with it: use it unless the chosen
      // provider already has a key, and leave the Gemini-only free plan.
      if (s.isFree) await s.set('plan', 'paid');
      if (!s.hasKey(Settings.keyFor(s.llmProvider))) {
        await s.set('llmProvider', 'openrouter');
      }
      messenger.showSnackBar(SnackBar(content: Text(t('openrouter_done'))));
    } else if (error != null &&
        !(error is OpenRouterAuthException &&
            (error as OpenRouterAuthException).code == 'canceled')) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            t('openrouter_failed').replaceAll('{e}', sayError(error!)),
          ),
        ),
      );
    }
  }

  Future<String?> _askCode() {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(t('openrouter_code')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('openrouter_code_hint')),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              autofocus: true,
              autocorrect: false,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text),
            child: Text(t('save')),
          ),
        ],
      ),
    ).whenComplete(() => disposeAfterDialog(c));
  }

  @override
  Widget build(BuildContext context) {
    final connected = Settings.instance.hasKey(ApiKey.openrouter);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(connected ? Icons.link : Icons.login),
      title: Text(t('openrouter_connect')),
      subtitle: Text(
        connected ? t('openrouter_connected') : t('openrouter_connect_desc'),
      ),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _busy ? null : _connect,
    );
  }
}
