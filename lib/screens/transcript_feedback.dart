import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/bug_report.dart';
import 'error_note.dart' show sayError;
import '../services/transcript_feedback.dart';

/// Under a transcript: "Is this right?" with thumbs up / down and a
/// "Report a problem" button that saves a report and opens the share sheet.
class TranscriptFeedback extends StatefulWidget {
  const TranscriptFeedback({super.key, required this.m});
  final Meeting m;

  @override
  State<TranscriptFeedback> createState() => _TranscriptFeedbackState();
}

class _TranscriptFeedbackState extends State<TranscriptFeedback> {
  bool? _rated;

  Future<void> _good() async {
    setState(() => _rated = true);
    await saveTranscriptRating(widget.m, good: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('tf_thanks'))));
  }

  Future<void> _report({bool fromThumb = false}) async {
    if (fromThumb) setState(() => _rated = false);
    final sent = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _ReportSheet(m: widget.m),
    );
    if (fromThumb && sent != true) {
      // Thumbs down without a report still counts.
      await saveTranscriptRating(widget.m, good: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        children: [
          Text(
            t('tf_question'),
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          IconButton(
            tooltip: t('tf_good'),
            isSelected: _rated == true,
            icon: const Icon(Icons.thumb_up_alt_outlined, size: 20),
            selectedIcon: const Icon(Icons.thumb_up_alt, size: 20),
            onPressed: _rated == null ? _good : null,
          ),
          IconButton(
            tooltip: t('tf_bad'),
            isSelected: _rated == false,
            icon: const Icon(Icons.thumb_down_alt_outlined, size: 20),
            selectedIcon: const Icon(Icons.thumb_down_alt, size: 20),
            onPressed: _rated == null ? () => _report(fromThumb: true) : null,
          ),
          TextButton.icon(
            icon: const Icon(Icons.bug_report_outlined, size: 18),
            label: Text(t('tf_report')),
            onPressed: _report,
          ),
        ],
      ),
    );
  }
}

/// Picks what is wrong, takes a note, and saves and shares the report.
class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.m});
  final Meeting m;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String _problem = 'invented';
  bool _withText = false;
  bool _busy = false;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await saveTranscriptRating(widget.m, good: false, problem: _problem);
      final text = await buildTranscriptReport(
        widget.m,
        problem: _problem,
        note: _note.text,
        withText: _withText,
      );
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 16)
          .replaceAll(RegExp(r'[:T]'), '-');
      final name = 'meetnote-transcript-report-$stamp.txt';
      final saved = await saveBugReport(name, text);
      if (saved != null) {
        messenger.showSnackBar(
          SnackBar(content: Text(t('bug_saved').replaceAll('{path}', saved))),
        );
      }
      final tmp = File(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$name',
      );
      await tmp.writeAsString(text, flush: true);
      nav.pop(true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tmp.path)],
          subject: '${Brand.name} transcript report',
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(sayError(e))));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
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
            Text(t('tf_title'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final p in transcriptProblems)
                  ChoiceChip(
                    label: Text(t('tf_kind_$p')),
                    selected: _problem == p,
                    onSelected: (_) => setState(() => _problem = p),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: t('tf_note'),
                border: const OutlineInputBorder(),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _withText,
              onChanged: (v) => setState(() => _withText = v ?? false),
              title: Text(t('tf_with_text')),
            ),
            Text(t('tf_desc'), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : _send,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.share),
                label: Text(t('tf_send')),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
