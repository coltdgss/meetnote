import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/account.dart';

/// Why AI content is reported, as the server knows it (server/src/reports.ts).
const aiReportReasons = ['offensive', 'wrong', 'privacy', 'other'];

/// The longest text the server keeps.
const _maxText = 4000;

final _time = RegExp(r'^\s*\d+(:\d\d)+\s*$');

/// The text in a part of a report, one item a line, without keys, line
/// numbers and times. The user can cut it down before sending.
String plainAiText(Object? part) {
  final out = <String>[];
  void walk(Object? v) {
    if (v is Map) {
      v.values.forEach(walk);
    } else if (v is List) {
      v.forEach(walk);
    } else if (v is String && v.trim().isNotEmpty && !_time.hasMatch(v)) {
      out.add(v.trim());
    }
  }

  walk(part);
  return out.join('\n');
}

/// "Report AI content" under something AI wrote. Commercial edition only:
/// the full edition talks to the user's own AI provider.
class ReportAiButton extends StatelessWidget {
  const ReportAiButton({super.key, required this.place, required this.text});

  /// 'report' or 'answer'.
  final String place;

  /// What AI wrote, offered for the user to include.
  final String Function() text;

  @override
  Widget build(BuildContext context) {
    if (!isPlayEdition) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        icon: const Icon(Icons.flag_outlined, size: 18),
        label: Text(t('air_button')),
        onPressed: () => reportAi(context, place: place, text: text()),
      ),
    );
  }
}

Future<void> reportAi(
  BuildContext context, {
  required String place,
  required String text,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ReportAiSheet(place: place, text: text),
);

class _ReportAiSheet extends StatefulWidget {
  const _ReportAiSheet({required this.place, required this.text});
  final String place;
  final String text;

  @override
  State<_ReportAiSheet> createState() => _ReportAiSheetState();
}

class _ReportAiSheetState extends State<_ReportAiSheet> {
  final _note = TextEditingController();
  late final _text = TextEditingController(
    text: '${widget.text.characters.take(_maxText)}',
  );
  String? _reason;
  bool _withText = false;
  bool _busy = false;
  bool _failed = false;

  /// The report's number once the server has it.
  String? _sent;

  @override
  void dispose() {
    _note.dispose();
    _text.dispose();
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
        reason: _reason!,
        place: widget.place,
        note: _note.text,
        text: _withText ? _text.text : '',
      );
    } catch (e) {
      debugPrint('report not sent: $e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = id;
      _failed = id == null;
    });
  }

  List<Widget> _done() => [
    SelectableText(t('air_thanks').replaceAll('{id}', _sent!)),
    const SizedBox(height: 12),
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).closeButtonLabel),
      ),
    ),
  ];

  List<Widget> _form(ThemeData theme) => [
    Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final r in aiReportReasons)
          ChoiceChip(
            label: Text(t('air_$r')),
            selected: _reason == r,
            onSelected: _busy ? null : (_) => setState(() => _reason = r),
          ),
      ],
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _note,
      minLines: 2,
      maxLines: 5,
      maxLength: 1000,
      decoration: InputDecoration(
        labelText: t('air_note'),
        border: const OutlineInputBorder(),
      ),
    ),
    if (widget.text.isNotEmpty)
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _withText,
        onChanged: _busy ? null : (v) => setState(() => _withText = v ?? false),
        title: Text(t('air_with_text')),
      ),
    if (_withText)
      TextField(
        key: const ValueKey('air_text'),
        controller: _text,
        minLines: 3,
        maxLines: 8,
        maxLength: _maxText,
        decoration: InputDecoration(
          helperText: t('air_text'),
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
      ),
    const SizedBox(height: 8),
    Text(t('air_desc'), style: theme.textTheme.bodySmall),
    if (_failed)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          t('air_failed'),
          style: TextStyle(color: theme.colorScheme.error),
        ),
      ),
    const SizedBox(height: 12),
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: FilledButton.icon(
        onPressed: _busy || _reason == null ? null : _send,
        icon: _busy
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.send_outlined),
        label: Text(t('air_send')),
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('air_title'), style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              ...(_sent == null ? _form(theme) : _done()),
            ],
          ),
        ),
      ),
    );
  }
}
