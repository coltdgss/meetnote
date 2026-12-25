import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../languages.dart';

/// Most languages that can be ticked for one meeting: speech recognition
/// mixes them up more with each one added.
const maxBoardLangs = 5;

/// Opens the board where the spoken languages of a meeting are ticked,
/// starting from meeting language [current]. [onChanged] gets the language
/// or mix at each tick, never with nothing ticked.
Future<void> showLangBoard(
  BuildContext context, {
  required String current,
  required ValueChanged<String> onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => LangBoard(current: current, onChanged: onChanged),
);

/// The board: a cell per language, 1 to [maxBoardLangs] of them ticked.
class LangBoard extends StatefulWidget {
  const LangBoard({super.key, required this.current, required this.onChanged});
  final String current;
  final ValueChanged<String> onChanged;

  @override
  State<LangBoard> createState() => _LangBoardState();
}

class _LangBoardState extends State<LangBoard> {
  late final Set<String> _picked = {...spokenParts(widget.current)};

  /// Detecting the language, until one is ticked.
  late bool _auto = widget.current == 'auto';

  /// The meeting-only languages are folded away unless one is ticked.
  late bool _more = extraMeetingLanguages.any((l) => _picked.contains(l.code));

  void _toggle(String code) {
    setState(() {
      if (!_picked.remove(code)) _picked.add(code);
    });
    // With nothing ticked (on the way to another language) the last choice
    // stays in use.
    if (_picked.isEmpty) return;
    _auto = false;
    widget.onChanged(mixCode(_picked));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final full = _picked.length >= maxBoardLangs;
    final auto = _picked.isEmpty && _auto;
    final hint = auto
        ? t('lang_board_auto')
        : _picked.isEmpty
        ? t('lang_board_need')
        : full
        ? t('lang_board_full').replaceAll('{n}', '${_picked.length}')
        : t('lang_board_hint');
    Widget grid(List<AppLanguage> langs) => LayoutBuilder(
      builder: (context, box) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: box.maxWidth >= 560 ? 4 : 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          // Room for large text sizes.
          mainAxisExtent: max(
            56,
            MediaQuery.textScalerOf(context).scale(20) + 32,
          ),
        ),
        itemCount: langs.length,
        itemBuilder: (_, i) {
          final l = langs[i];
          final on = _picked.contains(l.code);
          return _LangCell(
            key: ValueKey('board-${l.code}'),
            lang: l,
            picked: on,
            onTap: full && !on ? null : () => _toggle(l.code),
          );
        },
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('lang_mix_title'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_picked.length}/$maxBoardLangs',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                hint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: _picked.isEmpty && !auto
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                grid(appLanguages),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('board-more'),
                    onPressed: () => setState(() => _more = !_more),
                    icon: Icon(_more ? Icons.expand_less : Icons.expand_more),
                    label: Text(
                      '${t('lang_board_more')} '
                      '(${extraMeetingLanguages.length})',
                    ),
                  ),
                ),
                if (_more) grid(extraMeetingLanguages),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const ValueKey('board-done'),
                onPressed: _picked.isEmpty && !auto
                    ? null
                    : () => Navigator.pop(context),
                child: Text(t('lang_board_done')),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One language of the board. The whole cell is the tick box; it cannot be
/// tapped ([onTap] null) once enough others are ticked.
class _LangCell extends StatelessWidget {
  const _LangCell({
    super.key,
    required this.lang,
    required this.picked,
    this.onTap,
  });
  final AppLanguage lang;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = picked ? scheme.onPrimaryContainer : scheme.onSurface;
    return Semantics(
      checked: picked,
      enabled: onTap != null,
      label: lang.native,
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .45 : 1,
        child: Material(
          color: picked ? scheme.primaryContainer : scheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: picked ? scheme.primary : scheme.outlineVariant,
              width: picked ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    picked ? Icons.check_box : Icons.check_box_outline_blank,
                    color: picked ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      lang.native,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: color),
                    ),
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
