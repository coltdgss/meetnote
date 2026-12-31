import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../languages.dart';

/// Most languages that can be ticked for one meeting: speech recognition
/// mixes them up more with each one added.
const maxBoardLangs = 5;

/// Opens the board where the spoken languages of a meeting are ticked,
/// starting from meeting language [current]. [onChanged] gets the language
/// or mix at each tick, never with nothing ticked. [title] replaces the
/// usual one; with [auto], detecting the language can be chosen too.
Future<void> showLangBoard(
  BuildContext context, {
  required String current,
  required ValueChanged<String> onChanged,
  String? title,
  bool auto = false,
}) => _show(
  context,
  LangBoard(current: current, onChanged: onChanged, title: title, auto: auto),
);

/// Opens the same board for the language of a report: one language, two for
/// a bilingual report, or the language of the meeting (unless [meeting] is
/// false). Returns null when closed without a change.
Future<String?> pickReportLang(
  BuildContext context,
  String current, {
  String? title,
  bool meeting = true,
}) async {
  String? v;
  await _show(
    context,
    LangBoard(
      current: current,
      onChanged: (x) => v = x,
      title: title,
      report: true,
      auto: meeting,
    ),
  );
  return v;
}

Future<void> _show(BuildContext context, LangBoard board) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => board,
    );

/// Name of a report language: "Same as the meeting", one language, or
/// "Bilingual: 日本語 + English".
String reportLangName(String code) {
  final parts = reportLangs(code);
  final names = parts.map((c) => languageOf(c)!.native).join(' + ');
  return switch (parts.length) {
    0 => t('lang_meeting'),
    1 => names,
    _ => t('lang_bilingual').replaceAll('{x}', names),
  };
}

/// A form field that shows a language and opens its board, drawn like the
/// drop-down lists around it.
class LangField extends StatelessWidget {
  const LangField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.help,
  });
  final String label;
  final String value;
  final String? help;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 3,
          enabled: onTap != null,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.checklist),
        ),
        child: Text(value),
      ),
    ),
  );
}

/// Most languages one report is written in.
const maxReportLangs = 2;

/// The board: a cell per language, 1 to [maxBoardLangs] of them ticked, or
/// 1 to [maxReportLangs] for a [report].
class LangBoard extends StatefulWidget {
  const LangBoard({
    super.key,
    required this.current,
    required this.onChanged,
    this.title,
    this.report = false,
    this.auto = false,
  });
  final String current;
  final ValueChanged<String> onChanged;
  final String? title;

  /// Languages of a report, not of the speech.
  final bool report;

  /// Offers the choice without ticks: detecting the spoken language, or
  /// the language of the meeting for a [report].
  final bool auto;

  @override
  State<LangBoard> createState() => _LangBoardState();
}

class _LangBoardState extends State<LangBoard> {
  late final Set<String> _picked = {
    ...(widget.report ? reportLangs : spokenParts)(widget.current),
  };

  /// A report of the commercial edition: one language, or its only pair.
  bool get _onePair => widget.report && isPlayEdition;

  int get _max => widget.report ? maxReportLangs : maxBoardLangs;

  /// The code of the choice without ticks.
  String get _autoCode => widget.report ? 'meeting' : 'auto';

  /// That choice is in use, until a language is ticked.
  late bool _auto = widget.current == _autoCode;

  /// The meeting-only languages are folded away unless one is ticked.
  late bool _more = extraMeetingLanguages.any((l) => _picked.contains(l.code));

  /// Reports are offered in the interface languages, which headings and PDF
  /// fonts cover; one already written in another language keeps it.
  late final bool _foldable = !widget.report || _more;

  void _toggle(String code) {
    setState(() {
      if (_picked.remove(code)) return;
      // Where few pairs are offered, another language takes the place of
      // the ticked one.
      if (_onePair && !_picked.every((x) => canPair(x, code))) _picked.clear();
      _picked.add(code);
    });
    // With nothing ticked (on the way to another language) the last choice
    // stays in use.
    if (_picked.isEmpty) return;
    _auto = false;
    widget.onChanged(widget.report ? reportCode(_picked) : mixCode(_picked));
  }

  void _setAuto() {
    setState(() {
      _picked.clear();
      _auto = true;
    });
    widget.onChanged(_autoCode);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final full = !_onePair && _picked.length >= _max;
    final auto = _picked.isEmpty && _auto;
    final hint = auto
        ? t(widget.report ? 'report_board_meeting' : 'lang_board_auto')
        : _picked.isEmpty
        ? t('lang_board_need')
        : full
        ? t('lang_board_full').replaceAll('{n}', '${_picked.length}')
        : t(widget.report ? 'report_board_hint' : 'lang_board_hint');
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
            label: l.native,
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
                      widget.title ??
                          t(widget.report ? 'output_lang' : 'lang_mix_title'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (!_onePair) ...[
                    const SizedBox(width: 12),
                    Text(
                      '${_picked.length}/$_max',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ],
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
                if (widget.auto) ...[
                  _LangCell(
                    key: const ValueKey('board-auto'),
                    label: t(widget.report ? 'lang_meeting' : 'lang_auto'),
                    picked: auto,
                    single: true,
                    onTap: _setAuto,
                  ),
                  const SizedBox(height: 8),
                ],
                grid(appLanguages),
                if (_foldable) ...[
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
    required this.label,
    required this.picked,
    this.single = false,
    this.onTap,
  });
  final String label;
  final bool picked;

  /// Stands alone instead of being ticked with others.
  final bool single;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = picked ? scheme.onPrimaryContainer : scheme.onSurface;
    return Semantics(
      checked: picked,
      enabled: onTap != null,
      label: label,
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
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: single ? 14 : 0,
              ),
              child: Row(
                children: [
                  Icon(
                    single
                        ? (picked
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked)
                        : picked
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    color: picked ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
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
