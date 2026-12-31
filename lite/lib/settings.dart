import 'package:shared_preferences/shared_preferences.dart';

import 'export.dart';

/// User settings, kept on the phone only.
class Settings {
  static late SharedPreferences _p;
  static Future<void> init() async => _p = await SharedPreferences.getInstance();

  /// Display language code; empty means follow the phone.
  static String get uiLanguage => _p.getString('ui_language') ?? '';
  static Future<void> setUiLanguage(String v) => _p.setString('ui_language', v);

  /// Meeting language picked by default on the record screen.
  static String get meetingLanguage => _p.getString('last_lang') ?? '';
  static Future<void> setMeetingLanguage(String v) => _p.setString('last_lang', v);

  /// Languages the user's meetings are in, chosen during setup.
  static List<String> get myLanguages => _p.getStringList('my_languages') ?? const [];
  static Future<void> setMyLanguages(List<String> v) =>
      _p.setStringList('my_languages', v);

  static String get lastProject => _p.getString('last_project') ?? '';
  static Future<void> setLastProject(String v) => _p.setString('last_project', v);

  /// Group lines by speaker when the speaker pack is installed.
  static bool get splitSpeakers => _p.getBool('split_speakers') ?? true;
  static Future<void> setSplitSpeakers(bool v) => _p.setBool('split_speakers', v);

  /// Show the consent reminder on the record screen.
  static bool get consentReminder => _p.getBool('consent_reminder') ?? true;
  static Future<void> setConsentReminder(bool v) => _p.setBool('consent_reminder', v);

  static ExportFormat get exportFormat =>
      ExportFormat.values.asNameMap()[_p.getString('export_format')] ??
      ExportFormat.docx;
  static Future<void> setExportFormat(ExportFormat v) =>
      _p.setString('export_format', v.name);

  /// The setup guide was finished or skipped once.
  static bool get setupSeen => _p.getBool('setup_seen') ?? false;
  static Future<void> setSetupSeen(bool v) => _p.setBool('setup_seen', v);

  /// The home reminder about unfinished setup was closed.
  static bool get setupBannerHidden => _p.getBool('setup_banner_hidden') ?? false;
  static Future<void> setSetupBannerHidden(bool v) =>
      _p.setBool('setup_banner_hidden', v);

  /// Record from a wired or Bluetooth microphone when one is connected.
  static bool get preferExternalMic => _p.getBool('prefer_external_mic') ?? true;
  static Future<void> setPreferExternalMic(bool v) =>
      _p.setBool('prefer_external_mic', v);

  /// Show the tips for clear sound on the record screen.
  /// What this phone's microphones can do, as last read (JSON).
  static String get deviceAudioJson => _p.getString('device_audio') ?? '';
  static Future<void> setDeviceAudioJson(String v) => _p.setString('device_audio', v);

  /// "near" (close, the default) or "far" (meeting room).
  static String get micMode => _p.getString('mic_mode') ?? 'near';
  static Future<void> setMicMode(String v) => _p.setString('mic_mode', v);

  /// Remove noise and even out the level before transcribing new meetings.
  static bool get cleanAudio => _p.getBool('clean_audio') ?? true;
  static Future<void> setCleanAudio(bool v) => _p.setBool('clean_audio', v);

  /// Show words while recording; null until the user chooses, then the
  /// phone's strength decides (see live_text.dart).
  static bool? get liveText => _p.getBool('live_text');
  static Future<void> setLiveText(bool v) => _p.setBool('live_text', v);

  static bool get recordTips => _p.getBool('record_tips') ?? true;
  static Future<void> setRecordTips(bool v) => _p.setBool('record_tips', v);

  /// The user's own words and fixes, as JSON (see words.dart).
  static String get wordsJson => _p.getString('words') ?? '';
  static Future<void> setWordsJson(String v) => _p.setString('words', v);

  /// The user chose to keep quality statistics on the phone (off by default).
  static bool get statsEnabled => _p.getBool('stats_enabled') ?? false;
  static Future<void> setStatsEnabled(bool v) => _p.setBool('stats_enabled', v);
  static String get statsJson => _p.getString('stats') ?? '';
  static Future<void> setStatsJson(String v) => _p.setString('stats', v);

  /// Copy meetings to the user's own Google Drive (off until they connect).
  static bool get backupOn => _p.getBool('backup_on') ?? false;
  static Future<void> setBackupOn(bool v) => _p.setBool('backup_on', v);

  /// Include the recordings, not only the text.
  static bool get backupAudio => _p.getBool('backup_audio') ?? true;
  static Future<void> setBackupAudio(bool v) => _p.setBool('backup_audio', v);

  /// Only on Wi-Fi or another connection that isn't charged by the amount.
  static bool get backupWifiOnly => _p.getBool('backup_wifi_only') ?? true;
  static Future<void> setBackupWifiOnly(bool v) => _p.setBool('backup_wifi_only', v);

  /// The Google account the copies go to, as Drive reports it.
  static String get backupAccount => _p.getString('backup_account') ?? '';
  static Future<void> setBackupAccount(String v) => _p.setString('backup_account', v);

  /// When the last full copy finished (ISO time), empty if never.
  static String get backupLast => _p.getString('backup_last') ?? '';
  static Future<void> setBackupLast(String v) => _p.setString('backup_last', v);
}
