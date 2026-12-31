import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

const _files = MethodChannel('meetnote/files');

/// An AI app on this phone that takes shared files: how to address it, and
/// its name.
typedef AiApp = ({String id, String name});

/// The AI apps installed here. Empty where the system does not tell.
Future<List<AiApp>> installedAiApps() async {
  if (!Platform.isAndroid) return const [];
  try {
    final list = await _files.invokeListMethod<Map>('aiApps');
    return [
      for (final a in list ?? const <Map>[])
        (id: '${a['id']}', name: '${a['name']}'),
    ];
  } on PlatformException {
    return const [];
  } on MissingPluginException {
    return const [];
  }
}

/// Opens the share sheet for [paths]. [aiPrompt] becomes the message text
/// only when the user picks an AI app (Claude, ChatGPT, Gemini...), so it
/// waits in the chat box next to the file; mail and chat apps for people
/// get [text] instead. Only Android can tell the apps apart: elsewhere
/// everyone gets [text]. With [app] that AI app opens at once, without the
/// sheet. [toast] shows on top of the app that opened.
Future<void> shareWithAiPrompt({
  required List<String> paths,
  required String subject,
  required String aiPrompt,
  String? text,
  String? app,
  String? toast,
}) async {
  if (Platform.isAndroid) {
    try {
      final ok = await _files.invokeMethod<bool>('shareWithAiPrompt', {
        'paths': paths,
        'subject': subject,
        'text': text,
        'aiPrompt': aiPrompt,
        'app': app,
        'toast': toast,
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
      // An empty text is refused, and nothing would be shared.
      text: (text ?? '').trim().isEmpty ? null : text,
    ),
  );
}
