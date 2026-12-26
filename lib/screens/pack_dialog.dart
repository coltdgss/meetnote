import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/ai_prompts.dart';
import '../services/export_mark.dart';
import '../services/meeting_file.dart';
import '../services/export.dart';
import '../services/pack.dart';
import '../services/share_ai.dart';
import '../settings.dart';
import '../storage.dart';
import 'widgets.dart';

/// What the user chose to send: report format, with recordings or not,
/// one .zip or loose files, and whether to send or keep on the phone.
typedef PackChoice = ({String format, bool audio, bool zip, bool save});

/// Asks how to send [meetings], then builds the files in the background
/// and opens the share sheet (or saves them in Download/MeetNote).
Future<void> sendMeetings(BuildContext context, List<Meeting> meetings) async {
  if (meetings.isEmpty) return;
  final store = MeetingStore.instance;
  final items = <PackItem>[
    for (final m in meetings)
      (meeting: m, title: displayTitle(m), audioPath: await store.audioPath(m)),
  ];
  if (!context.mounted) return;
  final choice = await showDialog<PackChoice>(
    context: context,
    builder: (_) => _PackDialog(count: items.length, audio: audioBytes(items)),
  );
  if (choice == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text(t('pack_making').replaceAll('{n}', '${items.length}')),
    ),
  );
  final s = Settings.instance;
  final d = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  try {
    final dir = choice.save
        ? await exportFolder()
        : Directory(
            '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}send',
          );
    // Files sent last time are no longer needed.
    if (!choice.save && await dir.exists()) await dir.delete(recursive: true);
    final files = await packMeetings(
      items,
      format: choice.format,
      withAudio: choice.audio,
      zip: choice.zip,
      dir: dir,
      copyAudio: choice.save,
      zipName:
          'MeetNote ${d.year}-${two(d.month)}-${two(d.day)} (${items.length})',
      preferJapanese: s.outputLang == 'ja' || s.uiLang == 'ja',
    );
    messenger.hideCurrentSnackBar();
    Future<void> share() => shareWithAiPrompt(
      paths: [for (final f in files) f.path],
      aiPrompt: aiPrompt(
        aiReports.first,
        docLangOf(items.first.meeting),
        uiLang: s.effectiveUiLang,
        mark: exportMarkOn,
      ),
      subject: items.length == 1
          ? items.first.title
          : t('pack_subject').replaceAll('{n}', '${items.length}'),
    );
    if (choice.save) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            t('meeting_saved').replaceAll(
              '{p}',
              files.length == 1 ? files.first.path : files.first.parent.path,
            ),
          ),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(label: t('share_file'), onPressed: share),
        ),
      );
    } else {
      await share();
    }
  } catch (e) {
    debugPrint('pack failed: $e');
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            t(choice.format == 'pdf' ? 'pdf_failed' : 'save_failed'),
          ),
        ),
      );
  }
}

String _mb(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb < 10 ? mb.toStringAsFixed(1) : mb.round().toString();
}

class _PackDialog extends StatefulWidget {
  const _PackDialog({required this.count, required this.audio});
  final int count;
  final Future<int> audio;

  @override
  State<_PackDialog> createState() => _PackDialogState();
}

class _PackDialogState extends State<_PackDialog> {
  String _format = 'docx';
  bool _audio = false;
  late bool _zip = widget.count > 1;

  void _done(bool save) => Navigator.pop<PackChoice>(context, (
    format: _format,
    audio: _audio,
    zip: _zip,
    save: save,
  ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(t('pack_title').replaceAll('{n}', '${widget.count}')),
      contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  t('pack_format'),
                  style: theme.textTheme.labelLarge,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (f, label) in [
                    ('docx', 'Word'),
                    ('pdf', 'PDF'),
                    ('md', 'Markdown'),
                    ('txt', t('format_txt')),
                  ])
                    ChoiceChip(
                      key: ValueKey('pack_$f'),
                      label: Text(label),
                      selected: _format == f,
                      onSelected: (_) => setState(() => _format = f),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  t('pack_format_hint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<int>(
                future: widget.audio,
                builder: (_, snap) => CheckboxListTile(
                  key: const ValueKey('pack_audio'),
                  contentPadding: EdgeInsets.zero,
                  value: _audio,
                  onChanged: snap.data == 0
                      ? null
                      : (v) => setState(() => _audio = v ?? false),
                  title: Text(t('pack_audio')),
                  subtitle: snap.hasData
                      ? Text(
                          snap.data == 0
                              ? t('pack_audio_none')
                              : t('pack_audio_size')
                                    .replaceAll('{mb}', _mb(snap.data!)),
                        )
                      : null,
                ),
              ),
              SwitchListTile(
                key: const ValueKey('pack_zip'),
                contentPadding: EdgeInsets.zero,
                value: _zip,
                onChanged: (v) => setState(() => _zip = v),
                title: Text(t('pack_zip')),
                subtitle: Text(t(_zip ? 'pack_zip_on' : 'pack_zip_off')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        TextButton(
          key: const ValueKey('pack_save'),
          onPressed: () => _done(true),
          child: Text(t('pack_save')),
        ),
        FilledButton.icon(
          key: const ValueKey('pack_send'),
          onPressed: () => _done(false),
          icon: const Icon(Icons.send),
          label: Text(t('pack_send')),
        ),
      ],
    );
  }
}
