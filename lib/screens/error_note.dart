/// Errors as people see them: one plain sentence and what to do next. What
/// the system said is one tap away, without keys or signed links.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/app_log.dart';
import '../services/fetch_file.dart';
import '../services/http_util.dart';
import '../services/usage.dart';

/// The app's own reasons, which its sentence explains completely.
String? _known(String e) {
  final reset = nextFreeReset();
  final resetAt =
      '${reset.hour.toString().padLeft(2, '0')}:${reset.minute.toString().padLeft(2, '0')}';
  if (e.contains(dailyQuotaTag) || e.contains('limit_free_day')) {
    return t('limit_free_day').replaceAll('{time}', resetAt);
  }
  for (final k in ['limit_meetings_day', 'limit_budget', 'limit_credit']) {
    if (e.startsWith(k)) {
      return t(k).replaceAll('{x}', e.substring(k.length).trim());
    }
  }
  // A language pack is needed to transcribe on the device: 'pack_wifi|Name'.
  final pack = RegExp(r'(stt_pack_wifi|stt_pack_failed)\|(.+)').firstMatch(e);
  if (pack != null) return t(pack[1]!).replaceAll('{x}', pack[2]!.trim());
  for (final k in [
    'limit_plan',
    'limit_premium',
    'limit_pro',
    'limit_service',
    'missing_stt_key',
    'missing_llm_key',
    'no_speech',
    'processing_interrupted',
    'interrupted',
    'drive_signin_needed',
  ]) {
    // Not the end of another word, such as "download_interrupted".
    if (RegExp('(?<![a-z_])$k').hasMatch(e)) return t(k);
  }
  return null;
}

/// The sentence for error [e], never the raw message. [lead] says what
/// failed, for errors of no known kind.
String friendlyError(String? e, {String? lead}) {
  if (e == null || e.isEmpty) return '';
  final known = _known(e);
  if (known != null) return known;
  var kind = errorKind(e);
  // The user has no key, account or model of their own to look after there.
  if (isPlayEdition && const ['bad_key', 'quota', 'model'].contains(kind)) {
    kind = 'server';
  }
  if (kind == null) return '${lead ?? t('err_unknown')} ${t('err_next')}';
  final why = t(kind == 'signin' ? 'drive_signin_needed' : 'err_$kind');
  return lead == null ? why : '$lead $why';
}

/// [friendlyError] for a passing message; the rest goes to the log, which
/// is part of a bug report.
String sayError(Object e, {String? lead}) {
  debugPrint('shown as an error: $e');
  return friendlyError('$e', lead: lead);
}

/// The kind of a stored error message, for a plain-language explanation
/// (`err_...`), or null.
String? errorKind(String e) {
  if (e.contains(downloadInterrupted)) return 'download';
  if (e.contains(downloadRefused)) return 'download_server';
  if (RegExp(
    r'No space left|ENOSPC|errno = (28|112)\b|not enough space',
    caseSensitive: false,
  ).hasMatch(e)) {
    return 'storage';
  }
  if (e.contains('Google Drive (HTTP')) {
    if (e.contains('storageQuotaExceeded')) return 'drive_full';
    if (RegExp(r'ateLimitExceeded').hasMatch(e)) return 'quota';
    if (RegExp(r'\(HTTP 40[13]\)').hasMatch(e)) return 'signin';
    if (e.contains('(HTTP 404)')) return null;
  }
  if (RegExp(r'\(HTTP 40[13]\)').hasMatch(e)) return 'bad_key';
  // Gemini rejects a wrong key with HTTP 400.
  if (e.contains('API key not valid') || e.contains('API_KEY_INVALID')) {
    return 'bad_key';
  }
  if (RegExp(r'\(HTTP 4(02|29)\)').hasMatch(e)) return 'quota';
  // Claude says "credit balance is too low" with HTTP 400.
  if (RegExp(
    r'\(HTTP 400\).*(credit balance|billing|insufficient_quota)',
    caseSensitive: false,
  ).hasMatch(e)) {
    return 'quota';
  }
  if (RegExp(r'\(HTTP 404\).*model', caseSensitive: false).hasMatch(e)) {
    return 'model';
  }
  if (e.contains('(HTTP 413)')) return 'too_long';
  if (RegExp(r'\(HTTP 5\d\d\)').hasMatch(e)) return 'server';
  // Waited too long for an answer: not a lost connection, and trying the
  // same request again by itself would most likely wait just as long.
  if (e.contains('TimeoutException')) return 'timeout';
  if (RegExp(
    r'SocketException|ClientException|HandshakeException|Failed host lookup|Connection (reset|refused|closed)',
  ).hasMatch(e)) {
    return 'network';
  }
  // Android could not turn the recording into sound for the speech model.
  if (e.contains('PlatformException(decode')) return 'audio';
  if (e.contains('cut off') || e.contains('too long')) return 'too_long';
  return null;
}

/// Shows error [error] as one sentence, with its technical details behind
/// a small button when there are any worth sending to someone.
class ErrorNote extends StatelessWidget {
  const ErrorNote(
    this.error, {
    super.key,
    this.lead,
    this.color,
    this.recordingKept = false,
  });

  /// The raw message.
  final String error;
  final String? lead;
  final Color? color;

  /// Adds that the recording is safe, where a meeting failed.
  final bool recordingKept;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.error;
    final own = _known(error) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          [
            friendlyError(error, lead: lead),
            if (recordingKept && !own) t('err_rec_kept'),
          ].join(' '),
          style: TextStyle(color: c),
        ),
        if (!own && error.isNotEmpty) ErrorDetailsButton(error, color: c),
      ],
    );
  }
}

/// Opens what the system said about an error, to read or copy.
class ErrorDetailsButton extends StatelessWidget {
  const ErrorDetailsButton(this.details, {super.key, this.color});
  final String details;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
    key: const ValueKey('error_details'),
    style: TextButton.styleFrom(
      foregroundColor: color,
      padding: EdgeInsets.zero,
      textStyle: Theme.of(context).textTheme.bodySmall
          ?.copyWith(decoration: TextDecoration.underline),
    ),
    onPressed: () => _show(context),
    child: Text(t('err_details')),
  );

  Future<void> _show(BuildContext context) {
    final text = redactSecrets(details);
    final messenger = ScaffoldMessenger.of(context);
    return showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('err_details')),
        content: SingleChildScrollView(
          child: SelectableText(text, style: Theme.of(c).textTheme.bodySmall),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (c.mounted) Navigator.pop(c);
              messenger.showSnackBar(SnackBar(content: Text(t('err_copied'))));
            },
            child: Text(t('brief_copy')),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(t('ok'))),
        ],
      ),
    );
  }
}
