import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../languages.dart';
import '../services/key_check.dart';
import '../services/live_stt.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'meeting_lang_picker.dart';
import 'record_setup.dart' show pickChoice;
import 'widgets.dart';

/// How a meeting is recorded: transcribed, or also translated live between
/// the two languages of [translate] (e.g. vi+ja).
class RecordMode {
  const RecordMode({this.translate});
  final String? translate;
}

/// Asks, after the big record button, whether to transcribe only or to
/// translate as well. Null when closed without choosing.
Future<RecordMode?> showRecordMode(BuildContext context) =>
    showModalBottomSheet<RecordMode>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const RecordModeSheet(),
    );

class RecordModeSheet extends StatefulWidget {
  const RecordModeSheet({super.key});

  @override
  State<RecordModeSheet> createState() => _RecordModeSheetState();
}

class _RecordModeSheetState extends State<RecordModeSheet> {
  static final _key = Settings.keyFor(translateProvider);

  /// The budget or credit set for the translation service is used up.
  bool get _overLimit =>
      Usage.instance.overLimit(translateProvider, free: false);

  Future<void> _translate() async {
    final s = Settings.instance;
    if (!s.hasKey(_key)) {
      final saved = await showDialog<bool>(
        context: context,
        builder: (_) => const _KeyDialog(),
      );
      if (saved != true || !mounted) return;
    }
    Navigator.pop(
      context,
      RecordMode(translate: mixCode([s.translateA, s.translateB])),
    );
  }

  /// Picks one side of the pair; picking the other side's language swaps
  /// the two.
  Future<void> _pick(bool first) async {
    final s = Settings.instance;
    final now = first ? s.translateA : s.translateB;
    final other = first ? s.translateB : s.translateA;
    final v = await pickChoice(
      context,
      t('meeting_lang'),
      meetingLanguageOptions,
      now,
    );
    if (v == null || v == now) return;
    if (v == other) await s.set(first ? 'translateB' : 'translateA', now);
    await s.set(first ? 'translateA' : 'translateB', v);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final a = meetingLangName(s.translateA);
    final b = meetingLangName(s.translateB);
    return SafeArea(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('rec_mode_title'), style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                _ModeCard(
                  key: const ValueKey('mode_text'),
                  icon: Icons.notes,
                  title: t('rec_mode_text'),
                  text: t('rec_mode_text_desc'),
                  onTap: () => Navigator.pop(context, const RecordMode()),
                ),
                const SizedBox(height: 12),
                _ModeCard(
                  key: const ValueKey('mode_translate'),
                  icon: Icons.translate,
                  title: t('rec_mode_tr'),
                  text: t('rec_mode_tr_desc')
                      .replaceAll('{a}', a)
                      .replaceAll('{b}', b),
                  onTap: _overLimit ? null : _translate,
                  below: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          ActionChip(
                            key: const ValueKey('translate_a'),
                            label: Text(a),
                            onPressed: () => _pick(true),
                          ),
                          const Icon(Icons.swap_horiz, size: 20),
                          ActionChip(
                            key: const ValueKey('translate_b'),
                            label: Text(b),
                            onPressed: () => _pick(false),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t(
                          _overLimit
                              ? 'tr_limit'
                              : s.hasKey(_key)
                              ? 'tr_cost'
                              : 'tr_key_needed',
                        ),
                        style: _overLimit
                            ? small?.copyWith(color: theme.colorScheme.error)
                            : small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One mode, big enough to hit without looking twice.
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.below,
  });
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: scheme.primaryContainer,
                child: Icon(icon, size: 28, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(text),
                    if (below case final w?) ...[const SizedBox(height: 8), w],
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

/// Takes the translation service's key without leaving for Settings. It is
/// tried first: a wrong one would only show once the meeting runs.
class _KeyDialog extends StatefulWidget {
  const _KeyDialog();

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final k = Settings.keyFor(translateProvider);
    final value = _text.text.trim();
    if (value.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await checkApiKey(k, value).timeout(const Duration(seconds: 20));
      await Settings.instance.setKey(k, value);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyError('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = liveLabel(translateProvider);
    return AlertDialog(
      title: Text('$name API key'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('tr_key_needed')),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('translate_key'),
              controller: _text,
              autofocus: true,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: name,
                border: const OutlineInputBorder(),
                errorText: _error,
                errorMaxLines: 4,
              ),
            ),
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://console.soniox.com/'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(t('key_get').replaceAll('{x}', name)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(t('save')),
        ),
      ],
    );
  }
}
