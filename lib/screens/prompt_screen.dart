import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/ai_prompts.dart';
import '../services/my_prompts.dart';

/// Opens the instructions of [r], for a report in [lang]. True when the
/// user wants this kind of report; [choose] offers that.
Future<bool> openPrompt(
  BuildContext context,
  AiReport r,
  String lang, {
  bool choose = true,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PromptScreen(report: r, lang: lang, choose: choose),
      ),
    ) ??
    false;

/// The instructions of one kind of report. Locked whenever it opens and
/// after saving, so that a slip of the finger changes nothing.
class PromptScreen extends StatefulWidget {
  const PromptScreen({
    super.key,
    required this.report,
    required this.lang,
    this.choose = true,
  });
  final AiReport report;
  final String lang;
  final bool choose;

  @override
  State<PromptScreen> createState() => _PromptScreenState();
}

class _PromptScreenState extends State<PromptScreen> {
  late String _saved = promptFor(widget.report, widget.lang);
  late final _text = TextEditingController(text: _saved);
  final _focus = FocusNode();
  bool _locked = true;

  /// Says so in place of the lock's line, until it is opened again.
  bool _justSaved = false;

  bool get _own => widget.report.id == customReportId;
  bool get _dirty => _text.text.trim() != _saved.trim();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _locked = !_locked;
      _justSaved = false;
    });
    if (_locked) _focus.unfocus();
  }

  /// An emptied box brings the original back.
  Future<void> _save() async {
    await savePrompt(widget.report, widget.lang, _text.text);
    if (!mounted) return;
    _focus.unfocus();
    setState(() {
      _saved = promptFor(widget.report, widget.lang);
      _text.text = _saved;
      _locked = true;
      _justSaved = true;
    });
  }

  Future<bool> _sure(String question, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(question),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _original() async {
    if (!await _sure(t('ai_original_q'), t('ai_original')) || !mounted) return;
    _text.clear();
    await _save();
  }

  Future<void> _leave() async {
    final nav = Navigator.of(context);
    if (await _sure(t('ai_drop_q'), t('ai_drop'))) nav.pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final edited = promptEdited(widget.report);
    return ListenableBuilder(
      listenable: _text,
      builder: (context, _) => PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _leave();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              t(widget.report.nameKey) +
                  (edited ? ' (${t('ai_edited').toLowerCase()})' : ''),
            ),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (_own)
                        Text(t('ai_own_hint'))
                      else
                        Wrap(
                          spacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Icon(
                                        _locked ? Icons.lock : Icons.lock_open,
                                        size: 20,
                                        color: _locked
                                            ? theme.colorScheme.onSurfaceVariant
                                            : theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                  TextSpan(
                                    text: t(
                                      _justSaved
                                          ? 'ai_saved'
                                          : _locked
                                          ? 'ai_locked'
                                          : 'ai_unlocked',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              key: const ValueKey('ai_lock'),
                              onPressed: _toggle,
                              child: Text(t(_locked ? 'ai_unlock' : 'ai_lock')),
                            ),
                          ],
                        ),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('ai_prompt_text'),
                          controller: _text,
                          focusNode: _focus,
                          readOnly: _locked,
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          keyboardType: TextInputType.multiline,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            filled: _locked,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.end,
                        children: [
                          if (edited)
                            TextButton(
                              key: const ValueKey('ai_original'),
                              onPressed: _original,
                              child: Text(t('ai_original')),
                            ),
                          if (_dirty)
                            FilledButton.tonal(
                              key: const ValueKey('ai_save'),
                              onPressed: _save,
                              child: Text(t('save')),
                            ),
                          if (widget.choose)
                            FilledButton(
                              key: const ValueKey('ai_use'),
                              onPressed: () async {
                                final nav = Navigator.of(context);
                                if (_dirty) await _save();
                                nav.pop(true);
                              },
                              child: Text(t(_dirty ? 'ai_save_use' : 'ai_use')),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
