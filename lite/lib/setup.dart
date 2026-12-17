import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'langs.dart';
import 'native.dart';
import 'packs.dart';
import 'settings.dart';
import 'transcriber.dart';

/// How ready one meeting language is on this phone.
enum LangReady { phone, phoneDownloading, phoneCanDownload, pack, packNeeded, none }

/// What is set up and what is missing, for the setup guide and the home
/// reminder. Nothing here asks the user anything.
class SetupStatus {
  SetupStatus._(this.mic, this.notifications, this.battery, this.os, this.langStatus);

  final bool mic;
  final bool notifications;
  final bool battery;
  final OsSpeech os;
  final Map<String, LangReady> langStatus;

  bool get speakerPack => Packs.installed(packSpeaker);

  static LangReady readiness(String code, OsSpeech os) {
    final l = langOf(code);
    if (os.has(l.locale)) return LangReady.phone;
    final prefix = l.locale.split('-').first.toLowerCase();
    if (os.pending.any((x) => x.toLowerCase().startsWith(prefix))) {
      return LangReady.phoneDownloading;
    }
    if (os.canDownload(l.locale)) return LangReady.phoneCanDownload;
    final p = suggestPack(code);
    if (p == null) return LangReady.none;
    return Packs.installed(p) ? LangReady.pack : LangReady.packNeeded;
  }

  static Future<SetupStatus> check() async {
    final mic = await Native.micGranted();
    final notif = await FlutterForegroundTask.checkNotificationPermission() ==
        NotificationPermission.granted;
    final battery = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    final os = await Native.osSpeech();
    final mine = myLanguages();
    return SetupStatus._(mic, notif, battery, os, {
      for (final c in mine) c: readiness(c, os),
    });
  }

  /// The user's meeting languages, or a sensible guess from the display
  /// language before they choose.
  static List<String> myLanguages() {
    final v = Settings.myLanguages;
    if (v.isNotEmpty) return v;
    final ui = Settings.uiLanguage.isEmpty ? 'vi' : Settings.uiLanguage;
    return {ui, 'vi'}.where((c) => langs.any((l) => l.code == c)).toList();
  }

  bool _langOk(LangReady r) =>
      r == LangReady.phone || r == LangReady.pack || r == LangReady.phoneDownloading;

  /// Steps still worth doing. Battery and the speaker pack are recommended,
  /// the rest are needed.
  int get missing =>
      (mic ? 0 : 1) +
      (notifications ? 0 : 1) +
      (battery ? 0 : 1) +
      langStatus.values.where((r) => !_langOk(r)).length;
}
