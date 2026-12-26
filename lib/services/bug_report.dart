/// A bug report: one text file with what helps find a problem, and nothing
/// private (no API keys, no audio, no transcripts, no meeting titles).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../brand.dart';
import '../edition.dart';
import '../models.dart';
import '../platform.dart';
import '../settings.dart';
import 'account.dart';
import '../storage.dart';
import '../version.dart';
import 'app_log.dart';
import 'mic_devices.dart';

/// The report's text: app and device, settings that matter (never keys),
/// the latest meetings' status, steps, timings and errors, and the log.
Future<String> buildBugReport({List<Meeting>? meetings}) async {
  final s = Settings.instance;
  final list = meetings ?? await MeetingStore.instance.list();
  final recent = [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final b = StringBuffer()
    ..writeln('${Brand.name} bug report')
    ..writeln('created: ${DateTime.now().toIso8601String()}')
    ..writeln('version: ${versionLabel()}')
    ..writeln(
      'system: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    )
    ..writeln(
      'cpus: ${Platform.numberOfProcessors}, locale: ${Platform.localeName}',
    )
    ..writeln()
    ..writeln('## Settings (no keys)')
    ..writeln(
      'plan: ${isPlayEdition ? (Account.instance.isPro ? 'pro' : 'free') : s.plan}',
    )
    ..writeln('stt: ${s.effectiveStt}, live: ${s.effectiveLive ?? 'off'}')
    ..writeln('analysis: ${s.llmChain.join(' > ')}')
    ..writeln(
      'models: claude ${s.claudeModel}, gemini ${s.geminiModel}, '
      'openai ${s.openaiModel}',
    )
    ..writeln(
      'fast: claude ${s.claudeFastModel}, gemini ${s.geminiFastModel}, '
      'openai ${s.openaiFastModel}, fastReport ${s.fastReport}',
    )
    ..writeln(
      'mic: ${s.micMode}, quality ${s.audioQuality}, '
      'bluetooth ${s.useBluetoothMic}, '
      // Not its name: headsets are often named after their owner.
      'device ${s.micDevice.isEmpty
          ? 'auto'
          : s.micDevice == builtInMic
          ? builtInMic
          : 'chosen'}',
    )
    ..writeln(
      'languages: meeting ${s.meetingLang}, output ${s.outputLang}; '
      'mode ${s.analysisMode}; voiceMatch ${s.voiceMatch}; '
      'autoGlossary ${s.autoGlossary}',
    )
    ..writeln(
      'keys set: ${[for (final k in ApiKey.values)
        if (s.hasKey(k)) k.name].join(', ')}',
    )
    ..writeln()
    ..writeln('## Latest meetings (no titles or text)');
  for (final m in recent.take(10)) {
    var size = '';
    try {
      final f = File(await MeetingStore.instance.audioPath(m));
      if (await f.exists()) {
        size = '${(await f.length() / 1e6).toStringAsFixed(1)} MB';
      }
    } catch (_) {}
    b
      ..writeln(
        '- ${m.id} ${m.createdAt.toIso8601String()} status ${m.status.name}, '
        '${fmtTime(m.durationSec)}, ${m.segments.length} lines, '
        'audio ${m.audioFile} $size',
      )
      ..writeln(
        '  stt ${m.sttProvider ?? '-'}, live ${m.liveStt ?? '-'} '
        '(pending ${m.livePending}, gaps ${m.liveGaps.length}), '
        'mic gaps ${m.micGaps.length}, analysis ${m.llmProvider ?? '-'} '
        '${m.analysisMode ?? ''}'
        '${m.llmSkipped.isEmpty ? '' : ', skipped ${m.llmSkipped.join('/')}'}',
      );
    if (m.timings.isNotEmpty) {
      b.writeln(
        '  timings ${m.timings.entries.map((e) => '${e.key} ${(e.value / 1000).toStringAsFixed(1)}s').join(', ')}',
      );
    }
    if ((m.error ?? '').isNotEmpty) {
      b.writeln('  error ${redactSecrets(m.error!)}');
    }
  }
  b
    ..writeln()
    ..writeln('## Log')
    ..writeln(await AppLog.instance.read());
  return b.toString();
}

const _files = MethodChannel('meetnote/files');

/// Saves [text] as a file the user can find: Download/MeetNote on Android,
/// Documents/MeetNote/bug-reports on a computer. Returns where it went, or
/// null when it could not be saved there (it is shared anyway).
Future<String?> saveBugReport(String name, String text) async {
  try {
    if (Platform.isAndroid) {
      return await _files.invokeMethod<String>('saveDownload', {
        'name': name,
        'bytes': Uint8List.fromList(utf8.encode(text)),
      });
    }
    final dir = Directory(
      '${(await appDocumentsDir()).path}${Platform.pathSeparator}bug-reports',
    );
    await dir.create(recursive: true);
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsString(text, flush: true);
    return f.path;
  } catch (_) {
    return null;
  }
}
