import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/record_presets.dart';
import '../settings.dart';
import 'meeting_lang_picker.dart';
import 'widgets.dart' show confirmAction;

/// The saved recording setups as cards, two in a row, and one to make a
/// new one.
class PresetCards extends StatelessWidget {
  const PresetCards({
    super.key,
    required this.presets,
    required this.selected,
    required this.onPick,
    required this.onNew,
    required this.onChanged,
    this.onDefault,
  });

  final List<RecordPreset> presets;

  /// Id of the set in use as saved, if any.
  final String? selected;
  final ValueChanged<RecordPreset> onPick;
  final VoidCallback onNew;

  /// A set was renamed or deleted.
  final VoidCallback onChanged;

  /// Goes back to no set. When given, a first card for it is shown, marked
  /// while no set is [selected].
  final VoidCallback? onDefault;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = (box.maxWidth - 8) / 2;
      // Three lines of words: taller when the phone's text is larger.
      final height = 24 + MediaQuery.textScalerOf(context).scale(60);
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (onDefault case final use?)
            SizedBox(
              width: width,
              height: height,
              child: _choice(
                context,
                on: selected == null,
                title: t('meeting_setup_default'),
                subtitle: t('meeting_setup_default_sub'),
                onTap: use,
              ),
            ),
          for (final p in presets)
            SizedBox(width: width, height: height, child: _card(context, p)),
          SizedBox(width: width, height: height, child: _newCard(context)),
        ],
      );
    },
  );

  Widget _card(BuildContext context, RecordPreset p) => _choice(
    context,
    on: p.id == selected,
    title: p.name,
    subtitle:
        '${t('type_${p.meetingType}')} · ${meetingLangName(p.meetingLang)}',
    onTap: () => onPick(p),
    menu: (color) => PopupMenuButton<String>(
      iconColor: color,
      onSelected: (v) =>
          v == 'rename' ? _rename(context, p) : _delete(context, p),
      itemBuilder: (_) => [
        PopupMenuItem(value: 'rename', child: Text(t('preset_rename'))),
        PopupMenuItem(value: 'delete', child: Text(t('delete'))),
      ],
    ),
  );

  /// One card to tap, marked when [on].
  Widget _choice(
    BuildContext context, {
    required bool on,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Widget Function(Color? color)? menu,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: on,
      button: true,
      child: Card.outlined(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: on ? scheme.primaryContainer : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: on ? scheme.primary : scheme.outlineVariant,
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: on ? scheme.onPrimaryContainer : null,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: on
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (menu != null)
                menu(on ? scheme.onPrimaryContainer : null)
              else
                const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _newCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onNew,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(Icons.add, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t('preset_new'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, RecordPreset p) async {
    final name = await askPresetName(context, initial: p.name, except: p.id);
    if (name == null) return;
    await Settings.instance.savePreset(p.copyWith(name: name));
    onChanged();
  }

  Future<void> _delete(BuildContext context, RecordPreset p) async {
    final ok = await confirmAction(
      context,
      t('preset_delete_q').replaceAll('{x}', p.name),
      action: t('delete'),
      destructive: true,
    );
    if (!ok) return;
    await Settings.instance.deletePreset(p.id);
    onChanged();
  }
}

/// Asks for the name of a set, starting from [initial]. A name another set
/// has (other than [except]) is refused. Returns null when cancelled.
Future<String?> askPresetName(
  BuildContext context, {
  String initial = '',
  String? except,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PresetNameDialog(initial: initial, except: except),
);

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog({required this.initial, this.except});
  final String initial;
  final String? except;

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  late final _c = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final name = _c.text.trim();
    if (name.isEmpty) return;
    final taken = Settings.instance.presets.any(
      (p) =>
          p.id != widget.except && p.name.toLowerCase() == name.toLowerCase(),
    );
    if (taken) {
      setState(() => _error = t('preset_exists'));
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('preset_name')),
    content: TextField(
      controller: _c,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        hintText: t('preset_name_hint'),
        errorText: _error,
      ),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      FilledButton(onPressed: _save, child: Text(t('save'))),
    ],
  );
}
