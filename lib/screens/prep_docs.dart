/// The documents of a meeting's preparation (tài liệu cuộc họp): a button
/// that uploads them, and the list of what was uploaded.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../platform.dart';
import '../services/doc_text.dart';

/// Asks for files and reads their text. [onReading] is called once files
/// were chosen, before the reading starts. Returns the documents read and a
/// line that says how it went, or null when nothing was chosen.
Future<({List<PrepDoc> docs, String message})?> pickPrepDocs({
  VoidCallback? onReading,
}) async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: docExtensions,
  );
  if (files.isEmpty) return null;
  onReading?.call();
  final docs = <PrepDoc>[];
  final failed = <String, List<String>>{};
  try {
    for (final f in files) {
      final path = f.path;
      if (path == null) {
        failed.putIfAbsent('unreadable', () => []).add(f.name);
        continue;
      }
      try {
        docs.add(
          PrepDoc(
            name: f.name,
            text: await extractDocText(path, name: f.name),
          ),
        );
      } on DocTextException catch (e) {
        failed.putIfAbsent(e.reason, () => []).add(f.name);
      }
    }
  } finally {
    // The picker copied the files into the app's cache first.
    if (isAndroid) {
      try {
        await FilePicker.clearTemporaryFiles();
      } catch (e) {
        debugPrint('picker cache not cleared: $e');
      }
    }
  }
  return (
    docs: docs,
    message: [
      if (docs.isNotEmpty) t('doc_added').replaceAll('{n}', '${docs.length}'),
      for (final e in failed.entries)
        t('doc_failed_${e.key}').replaceAll('{x}', e.value.join(', ')),
    ].join(' '),
  );
}

/// Adds [more] to [docs]; a file uploaded again replaces its older text.
void addPrepDocs(List<PrepDoc> docs, List<PrepDoc> more) {
  for (final d in more) {
    final at = docs.indexWhere((x) => x.name == d.name);
    at < 0 ? docs.add(d) : docs[at] = d;
  }
}

/// Asks for text from outside the app (an email, a chat, notes), filled in
/// from the clipboard, or shows [edit] to change it. Returns null when
/// cancelled or left empty. Its name differs from those in [docs].
Future<PrepDoc?> pastePrepDoc(
  BuildContext context,
  List<PrepDoc> docs, {
  PrepDoc? edit,
}) async {
  var text = edit?.text ?? '';
  if (edit == null) {
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (e) {
      debugPrint('clipboard unreadable: $e');
    }
    if (!context.mounted) return null;
  }
  final typed = await showDialog<({String name, String text})>(
    context: context,
    // A tap beside it must not lose what was pasted.
    barrierDismissible: false,
    builder: (_) => _PasteDialog(name: edit?.name ?? '', text: text),
  );
  if (typed == null || typed.text.isEmpty) return null;
  var name = typed.name;
  if (name.isEmpty) {
    // Its first line tells it apart in the list.
    final line = typed.text.split('\n').first.trim();
    name = line.characters.length > 40 ? '${line.characters.take(40)}…' : line;
  }
  final base = name;
  for (var n = 2; docs.any((d) => !identical(d, edit) && d.name == name); n++) {
    name = '$base ($n)';
  }
  return PrepDoc(name: name, text: typed.text, pasted: true);
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog({required this.name, required this.text});
  final String name;
  final String text;

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  late final _name = TextEditingController(text: widget.name);
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t('doc_paste')),
    scrollable: true,
    content: SizedBox(
      width: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('paste_text'),
            controller: _text,
            autofocus: widget.text.isEmpty,
            minLines: 6,
            maxLines: 12,
            decoration: InputDecoration(
              hintText: t('doc_paste_hint'),
              hintMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('paste_name'),
            controller: _name,
            decoration: InputDecoration(
              labelText: t('doc_paste_name'),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(t('cancel')),
      ),
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) => FilledButton(
          key: const ValueKey('paste_save'),
          onPressed: _text.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, (
                  name: _name.text.trim(),
                  text: _text.text.trim(),
                )),
          child: Text(t('save')),
        ),
      ),
    ],
  );
}

/// The upload and paste buttons with the list of [docs], which it changes in place.
class PrepDocsBox extends StatefulWidget {
  const PrepDocsBox({super.key, required this.docs, required this.onChanged});

  final List<PrepDoc> docs;
  final VoidCallback onChanged;

  @override
  State<PrepDocsBox> createState() => _PrepDocsBoxState();
}

class _PrepDocsBoxState extends State<PrepDocsBox> {
  bool _reading = false;

  Future<void> _upload() async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final got = await pickPrepDocs(
        onReading: () {
          if (mounted) setState(() => _reading = true);
        },
      );
      if (got == null || !mounted) return;
      addPrepDocs(widget.docs, got.docs);
      widget.onChanged();
      message = got.message;
    } finally {
      if (mounted) setState(() => _reading = false);
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Pastes a new text, or changes [edit].
  Future<void> _paste([PrepDoc? edit]) async {
    final d = await pastePrepDoc(context, widget.docs, edit: edit);
    if (d == null || !mounted) return;
    final at = edit == null ? -1 : widget.docs.indexOf(edit);
    at < 0 ? widget.docs.add(d) : widget.docs[at] = d;
    widget.onChanged();
    setState(() {});
  }

  void _remove(PrepDoc d) {
    final at = widget.docs.indexOf(d);
    widget.docs.removeAt(at);
    widget.onChanged();
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(t('prep_removed').replaceAll('{x}', d.name)),
          action: SnackBarAction(
            label: t('undo'),
            onPressed: () {
              if (!mounted) return;
              widget.docs.insert(at.clamp(0, widget.docs.length), d);
              widget.onChanged();
              setState(() {});
            },
          ),
        ),
      );
  }

  /// Shows the text the app read from the file.
  void _show(PrepDoc d) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(d.name),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(child: SelectableText(d.text)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(MaterialLocalizations.of(c).closeButtonLabel),
        ),
      ],
    ),
  );

  static IconData _icon(PrepDoc d) => d.pasted
      ? Icons.content_paste
      : switch (d.name.split('.').last.toLowerCase()) {
          'pdf' => Icons.picture_as_pdf_outlined,
          'pptx' => Icons.slideshow_outlined,
          'xlsx' || 'csv' || 'tsv' => Icons.table_chart_outlined,
          _ => Icons.description_outlined,
        };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in widget.docs)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 12, right: 4),
              leading: Icon(_icon(d), color: theme.colorScheme.primary),
              title: Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                t('doc_chars').replaceAll('{n}', '${d.text.length}'),
              ),
              trailing: IconButton(
                tooltip: t('delete'),
                icon: const Icon(Icons.close),
                onPressed: () => _remove(d),
              ),
              onTap: () => d.pasted ? _paste(d) : _show(d),
            ),
          ),
        OutlinedButton.icon(
          key: const ValueKey('doc_upload'),
          icon: const Icon(Icons.upload_file),
          label: Text(t('doc_upload')),
          onPressed: _reading ? null : _upload,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('doc_paste'),
          icon: const Icon(Icons.content_paste),
          label: Text(t('doc_paste_from')),
          onPressed: _paste,
        ),
        if (_reading)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(t('doc_upload_hint'), style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }
}
