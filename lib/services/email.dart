import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import 'export.dart' show intentLines;

String _s(Object? v) => v == null ? '' : '$v'.trim();
List _list(Object? v) => v is List ? v : const [];

/// Short plain-text minutes for the body of an email: what was decided and
/// who does what. The full report goes in the attachment.
String emailBody(Meeting m, {bool attached = false}) {
  final a = m.analysis ?? const {};
  final o = a['overview'] is Map ? a['overview'] as Map : const {};
  final b = StringBuffer();
  final title = m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;
  final when = m.createdAt.toLocal().toString().substring(0, 16);
  b
    ..writeln(title)
    ..writeln('$when · ${fmtTime(m.durationSec)}')
    ..writeln();
  for (final k in const ['goal', 'outcome']) {
    if (_s(o[k]).isNotEmpty) b.writeln('${t('overview_$k')}: ${_s(o[k])}');
  }
  if (o.isNotEmpty) b.writeln();
  if (_s(a['summary']).isNotEmpty) {
    b
      ..writeln('${t('summary')}:')
      ..writeln(_s(a['summary']))
      ..writeln();
  }
  final ci = a['customer_intent'];
  if (ci is Map && _s(ci['primary']).isNotEmpty) {
    b.writeln('${t('customer_intent')}:');
    for (final line in intentLines(ci)) {
      b.writeln(line.replaceAll('**', ''));
    }
    b.writeln();
  }
  final highlights = [
    for (final h in _list(a['highlights']))
      if (h is Map && _s(h['text']).isNotEmpty)
        _s(h['text'])
      else if (h is String && h.trim().isNotEmpty)
        h.trim(),
  ];
  if (highlights.isNotEmpty) {
    b.writeln('${t('highlights')}:');
    for (final h in highlights) {
      b.writeln('- $h');
    }
    b.writeln();
  }
  void list(String title, Iterable<String> lines) {
    final l = [
      for (final x in lines)
        if (x.trim().isNotEmpty) x.trim(),
    ];
    if (l.isEmpty) return;
    b.writeln('$title:');
    for (final x in l) {
      b.writeln('- $x');
    }
    b.writeln();
  }

  list(t('topics'), [
    for (final e in _list(a['topics']))
      if (e is Map) _s(e['title']),
  ]);
  list(t('customer_questions'), [
    for (final e in _list(a['customer_questions']))
      if (e is Map && _s(e['question']).isNotEmpty)
        '${_s(e['question'])} → '
            '${e['answered'] == false || _s(e['answer']).isEmpty ? t('not_answered') : _s(e['answer'])}',
  ]);
  list(t('risks'), [
    for (final e in _list(a['risks']))
      if (e is Map) _s(e['text']) else if (e is String) e,
  ]);
  final decisions = [
    for (final d in _list(a['decisions']))
      if (d is Map && _s(d['status']) != 'changed' && _s(d['text']).isNotEmpty)
        _s(d['text']),
  ];
  if (decisions.isNotEmpty) {
    b.writeln('${t('decisions')}:');
    for (final d in decisions) {
      b.writeln('- $d');
    }
    b.writeln();
  }
  final items = [
    for (final e in _list(a['action_items']))
      if (e is Map && _s(e['task']).isNotEmpty) e,
  ];
  if (items.isNotEmpty) {
    b.writeln('${t('action_items')}:');
    for (final e in items) {
      final owner = _s(e['owner']), due = _s(e['due']);
      b.writeln(
        '- ${_s(e['task'])}'
        '${owner.isEmpty ? '' : ' — ${t('owner')}: $owner'}'
        '${due.isEmpty ? '' : ' — ${t('due')}: $due'}',
      );
    }
    b.writeln();
  }
  if (attached) b.writeln(t('email_attached'));
  b.writeln('— ${Brand.name}');
  return b.toString();
}

/// Splits what the user typed into email addresses.
List<String> parseRecipients(String text) => [
  for (final p in text.split(RegExp(r'[,;\s]+')))
    if (p.contains('@')) p.trim(),
];

/// A mailto: link. Mail apps on Windows cut long links, so the body is
/// shortened to [maxBody] characters.
Uri mailtoUri(
  List<String> to, {
  required String subject,
  required String body,
  int maxBody = 1500,
}) {
  var text = body;
  if (text.length > maxBody) text = '${text.substring(0, maxBody)}…';
  String enc(String v) => Uri.encodeComponent(v);
  return Uri.parse(
    'mailto:${to.map(enc).join(',')}?subject=${enc(subject)}&body=${enc(text)}',
  );
}

const _files = MethodChannel('meetnote/files');

/// Opens the user's mail app with the minutes filled in. On Android the
/// [attachment] is attached; elsewhere a mailto: link opens the mail app,
/// the whole body is put on the clipboard (long bodies are cut) and the
/// attachment is shown in Explorer to drag into the email.
/// Returns 'sent' when the mail app opened, 'manual' when the user must
/// attach the file by hand, or 'none' when no mail app answered.
Future<String> openEmail({
  required List<String> to,
  required String subject,
  required String body,
  File? attachment,
  String mime = 'application/pdf',
}) async {
  if (Platform.isAndroid) {
    final ok = await _files.invokeMethod<bool>('sendEmail', {
      'to': to,
      'subject': subject,
      'text': body,
      'path': attachment?.path,
      'mime': mime,
    });
    return ok == true ? 'sent' : 'none';
  }
  await Clipboard.setData(ClipboardData(text: body));
  final ok = await launchUrl(mailtoUri(to, subject: subject, body: body));
  if (!ok) return 'none';
  if (attachment != null && Platform.isWindows) {
    await Process.run('explorer.exe', ['/select,', attachment.path]);
    return 'manual';
  }
  return 'sent';
}
