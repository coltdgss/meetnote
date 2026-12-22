import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

const _files = MethodChannel('meetnote/files');

/// Opens the share sheet for [paths]. [aiPrompt] becomes the message text
/// only when the user picks an AI app (Claude, ChatGPT, Gemini...), so it
/// waits in the chat box next to the file; mail and chat apps for people
/// get [text] instead. Only Android can tell the apps apart: elsewhere
/// everyone gets [text].
Future<void> shareWithAiPrompt({
  required List<String> paths,
  required String subject,
  required String aiPrompt,
  String? text,
}) async {
  if (Platform.isAndroid) {
    try {
      final ok = await _files.invokeMethod<bool>('shareWithAiPrompt', {
        'paths': paths,
        'subject': subject,
        'text': text,
        'aiPrompt': aiPrompt,
      });
      if (ok == true) return;
    } on PlatformException {
      // The plain share sheet below still sends the files.
    } on MissingPluginException {
      // Same.
    }
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [for (final p in paths) XFile(p)],
      subject: subject,
      text: text,
    ),
  );
}
