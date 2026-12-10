part of '../meeting_screen.dart';

/// Asks whom to email the minutes to and what to attach.
class _EmailDialog extends StatefulWidget {
  const _EmailDialog({required this.initialTo});
  final String initialTo;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  late final _to = TextEditingController(text: widget.initialTo);
  var _attach = 'pdf';

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('send_email')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _to,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          maxLines: null,
          decoration: InputDecoration(
            labelText: t('email_to'),
            hintText: t('email_to_hint'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Text(t('email_attach'), style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [
            for (final k in const ['pdf', 'docx', 'none'])
              ButtonSegment(value: k, label: Text(t('attach_$k'))),
          ],
          selected: {_attach},
          onSelectionChanged: (v) => setState(() => _attach = v.first),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (to: _to.text, attach: _attach)),
        child: Text(t('send')),
      ),
    ],
  );
}
