/// Backup and two-way sync of the app's data with the user's own Google
/// Drive. No server: the phone talks to Drive directly with the user's
/// Google account.
///
/// What is synced: everything in the app's documents folder (meetings with
/// their audio, transcript and analysis, a readable report.md per meeting,
/// the project tree, speaker data) plus the glossary and what the app
/// learned. API keys are never uploaded.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n.dart';
import '../models.dart';
import '../projects.dart';
import '../screens/meeting_screen.dart';
import '../screens/record_screen.dart';
import '../settings.dart';
import '../storage.dart';
import 'app_log.dart';
import 'data_folder.dart';
import 'drive.dart';
import 'export.dart';
import 'google_desktop_auth.dart';
import 'keep_alive.dart';
import 'people.dart';
import 'my_context.dart';
import 'pipeline.dart';
import 'prep_store.dart';
import 'safe_file.dart';
import '../platform.dart';

/// Glossary and learned data, saved as a file so it travels with the rest.
const learnedFile = 'learned.json';

/// Files merged rather than replaced when both phones changed them.
const mergedFiles = {ProjectStore.fileName, learnedFile, PrepStore.syncPath};

enum DriveSetupProblem { canceled, notSetUp }

/// Windows signs in through the browser (google_desktop_auth.dart); the
/// phone uses Google Sign-In.
bool get _desktopAuth => !Platform.isAndroid && !Platform.isIOS;

/// Connecting to Drive failed before any data moved.
class DriveSetupException implements Exception {
  const DriveSetupException(this.problem, [this.detail = '']);
  final DriveSetupProblem problem;
  final String detail;

  @override
  String toString() => 'drive_${problem.name}: $detail';
}

class LocalInfo {
  const LocalInfo(this.mtime, this.size);
  final int mtime;
  final int size;
}

class SyncEntry {
  const SyncEntry(this.id, this.mtime, this.remoteModified);

  /// Drive file id.
  final String id;

  /// Local modification time (ms) when last synced.
  final int mtime;

  /// Drive modifiedTime when last synced.
  final String remoteModified;

  Map<String, dynamic> toJson() => {'id': id, 'm': mtime, 'r': remoteModified};

  factory SyncEntry.fromJson(Map<String, dynamic> j) => SyncEntry(
    '${j['id']}',
    (j['m'] as num?)?.toInt() ?? 0,
    '${j['r'] ?? ''}',
  );
}

enum SyncOp {
  upload,
  download,
  merge,
  deleteLocal,
  deleteRemote,
  record,
  forget,

  /// Changed on both sides since the last sync: the other side's copy is
  /// kept beside this one ([conflictSuffix]) for the user to choose.
  conflict,
}

/// Ending of the other phone's copy of a meeting edited on both, kept until
/// the user picks one. Never synced itself.
const conflictSuffix = '.conflict';

/// Whether a file is a meeting's own data, where an edit made on two phones
/// is kept for the user to choose instead of the newer one winning.
bool isMeetingJson(String relPath) {
  final parts = relPath.split('/');
  return parts.length == 3 &&
      parts.first == 'meetings' &&
      parts.last == 'meeting.json';
}

class SyncAction {
  const SyncAction(this.op, this.path, {this.remote});
  final SyncOp op;
  final String path;
  final DriveFile? remote;

  @override
  String toString() => '${op.name} $path';
}

int _remoteMtime(DriveFile f) =>
    int.tryParse(f.appProperties['mtime'] ?? '') ?? 0;

/// Decides what to do with every file. [state] is what both sides looked
/// like after the last sync; a file missing on one side that was synced
/// before was deleted there, otherwise it is new on the other side.
List<SyncAction> planSync({
  required Map<String, LocalInfo> local,
  required Map<String, DriveFile> remote,
  required Map<String, SyncEntry> state,
  Set<String> merged = mergedFiles,
  Set<String> offloaded = const {},
  Set<String> busyMeetings = const {},
  Set<String> conflicts = const {},
}) {
  final out = <SyncAction>[];
  // Deleted on another device but edited or restored from the trash here
  // since: that wins, and the meeting's other files (its audio) stay with
  // it. The same when its deletion on Drive was cut off half way.
  final editedHere = {
    for (final e in local.entries)
      if (isMeetingJson(e.key) &&
          state[e.key]?.mtime != e.value.mtime &&
          (!remote.containsKey(e.key) ||
              remote[e.key]!.modifiedTime == state[e.key]?.remoteModified))
        e.key.split('/')[1],
  };
  final paths = {...local.keys, ...remote.keys, ...state.keys}.toList()..sort();
  for (final p in paths) {
    // A meeting being recorded or processed is left out of the local scan;
    // without this it would look deleted here and be deleted on Drive (and
    // then on the other phones). It syncs once it is no longer busy.
    if (_inMeeting(p, busyMeetings)) continue;
    // Waiting for the user to choose between this phone's copy and the
    // other's: left as it is until then.
    if (conflicts.contains(p)) continue;
    final l = local[p], r = remote[p], s = state[p];
    final canMerge = merged.contains(p);
    if (l != null && r == null) {
      final deleted = s != null && !_inMeeting(p, editedHere);
      out.add(SyncAction(deleted ? SyncOp.deleteLocal : SyncOp.upload, p));
    } else if (l == null && r != null) {
      // Audio removed here on purpose to free space: Drive keeps the copy.
      if (s != null && offloaded.contains(p)) continue;
      out.add(
        SyncAction(
          s != null ? SyncOp.deleteRemote : SyncOp.download,
          p,
          remote: r,
        ),
      );
    } else if (l == null && r == null) {
      out.add(SyncAction(SyncOp.forget, p));
    } else {
      final rm = _remoteMtime(r!);
      final bool localChanged, remoteChanged;
      if (s == null) {
        final same = rm == l!.mtime && r.size == l.size;
        localChanged = !same;
        remoteChanged = !same;
      } else {
        localChanged = l!.mtime != s.mtime;
        remoteChanged = r.modifiedTime != s.remoteModified;
      }
      if (!localChanged && !remoteChanged) {
        // Same file on both sides; on a first sync, just remember it.
        if (s == null) out.add(SyncAction(SyncOp.record, p, remote: r));
        continue;
      }
      final SyncOp op;
      if (canMerge && remoteChanged) {
        op = SyncOp.merge;
      } else if (localChanged && !remoteChanged) {
        op = SyncOp.upload;
      } else if (remoteChanged && !localChanged) {
        op = SyncOp.download;
      } else if (s != null && isMeetingJson(p)) {
        // A meeting edited on both phones since the last sync: neither
        // edit is thrown away, the user chooses.
        op = SyncOp.conflict;
      } else {
        // Changed on both phones: the newer edit wins.
        op = rm > l.mtime ? SyncOp.download : SyncOp.upload;
      }
      out.add(SyncAction(op, p, remote: r));
    }
  }
  // Safety net: if Drive suddenly looks empty or very different (another
  // account, the folder deleted by hand), never delete many local files;
  // upload them again instead.
  final deletes = out.where((a) => a.op == SyncOp.deleteLocal).length;
  if (deletes > 3 && deletes * 4 > local.length) {
    return [
      for (final a in out)
        a.op == SyncOp.deleteLocal ? SyncAction(SyncOp.upload, a.path) : a,
    ];
  }
  return out;
}

/// Whether a file in the documents folder belongs in the backup.
/// Whether [relPath] is a file of one of the meetings [ids].
bool _inMeeting(String relPath, Set<String> ids) {
  if (ids.isEmpty) return false;
  final parts = relPath.split('/');
  return parts.length > 2 &&
      parts.first == 'meetings' &&
      ids.contains(parts[1]);
}

bool shouldSync(String relPath, {Set<String> busyMeetings = const {}}) {
  final parts = relPath.split('/');
  if (parts.any((p) => p.startsWith('.'))) return false;
  final name = parts.last;
  if (name.endsWith('.tmp') || name.endsWith('.part')) return false;
  if (name.endsWith(conflictSuffix)) return false;
  if (name.contains(damagedMark)) return false;
  if (name.startsWith('sync_state')) return false;
  // Backup zips saved beside the data (Downloads\MeetNote on Windows).
  if (parts.length == 1 &&
      name.startsWith('meetnote-backup-') &&
      name.endsWith('.zip')) {
    return false;
  }
  if (parts.first == 'flutter_assets') return false;
  if (parts.length > 2 &&
      parts.first == 'meetings' &&
      busyMeetings.contains(parts[1])) {
    return false;
  }
  return true;
}

List<String> _dedupe(List<String> items) {
  final seen = <String>{};
  return [
    for (final x in items)
      if (x.trim().isNotEmpty && seen.add(x.trim().toLowerCase())) x,
  ];
}

/// Combines two copies of learned.json; [mine] wins where both have a value.
///
/// [base] is what both sides held after the last sync, when known: something
/// in it that one side no longer has was removed there, so it stays removed.
/// Without it nothing can be told to be removed, and everything is kept.
Map<String, dynamic> mergeLearned(
  Map<String, dynamic> mine,
  Map<String, dynamic> theirs, {
  Map<String, dynamic>? base,
}) {
  List<String> list(Map j, String k) => [
    for (final v in (j[k] as List?) ?? const []) '$v',
  ];
  Map<String, String> map(Map j, String k) => {
    for (final e in ((j[k] as Map?) ?? const {}).entries)
      '${e.key}': '${e.value}',
  };
  final g1 = '${mine['glossary'] ?? ''}'.trim();
  final g2 = '${theirs['glossary'] ?? ''}'.trim();
  String glossary() {
    if (base != null) {
      final was = '${base['glossary'] ?? ''}'.trim();
      if (g1 == was) return g2;
      if (g2 == was) return g1;
    }
    return g1.isEmpty ? g2 : g1;
  }

  List<String> lists(String k) {
    String key(String x) => x.trim().toLowerCase();
    final a = list(mine, k), b = list(theirs, k);
    final all = _dedupe([...a, ...b]);
    // A list missing from one side comes from an older version of the app,
    // which does not know it: nothing was removed there.
    if (base == null || !mine.containsKey(k) || !theirs.containsKey(k)) {
      return all;
    }
    final inA = {for (final x in a) key(x)}, inB = {for (final x in b) key(x)};
    final was = {for (final x in list(base, k)) key(x)};
    return [
      for (final x in all)
        if (!was.contains(key(x)) ||
            (inA.contains(key(x)) && inB.contains(key(x))))
          x,
    ];
  }

  Map<String, String> maps(String k) {
    final a = map(mine, k), b = map(theirs, k);
    final all = {...b, ...a};
    if (base == null) return all;
    final was = map(base, k);
    return {
      for (final e in all.entries)
        if (!was.containsKey(e.key) ||
            (a.containsKey(e.key) && b.containsKey(e.key)))
          // Unchanged here: the other side's value is the newer one.
          e.key: a[e.key] == was[e.key] ? b[e.key] ?? e.value : e.value,
    };
  }

  return {
    'glossary': glossary(),
    for (final k in const [
      'learnedTerms',
      'knownPeople',
      'lessons',
      'termPairs',
    ])
      k: lists(k),
    for (final k in const ['learnedFixes', 'termMeanings']) k: maps(k),
    // An older version of the app does not know the edited prompts: what
    // is missing there was not removed.
    'aiPrompts':
        mine.containsKey('aiPrompts') && theirs.containsKey('aiPrompts')
        ? maps('aiPrompts')
        : {...map(theirs, 'aiPrompts'), ...map(mine, 'aiPrompts')},
    if (mine['myContext'] is Map || theirs['myContext'] is Map)
      'myContext': mergeContext(
        mine['myContext'],
        theirs['myContext'],
        base: base?['myContext'],
      ),
  };
}

/// Combines two copies of one of the [mergedFiles], as text. [base] is the
/// text both sides held after the last sync, when known.
String mergeFile(String path, String mine, String theirs, {String? base}) {
  if (path == PrepStore.syncPath) {
    return jsonEncode(
      mergePreps(
        jsonDecode(mine) as List,
        jsonDecode(theirs) as List,
        base: base == null ? null : jsonDecode(base) as List,
      ),
    );
  }
  final a = jsonDecode(mine) as Map<String, dynamic>;
  final b = jsonDecode(theirs) as Map<String, dynamic>;
  return jsonEncode(
    path == learnedFile
        ? mergeLearned(
            a,
            b,
            base: base == null
                ? null
                : jsonDecode(base) as Map<String, dynamic>,
          )
        : ProjectTree.merge(
            ProjectTree.fromJson(a),
            ProjectTree.fromJson(b),
          ).toJson(),
  );
}

Map<String, dynamic> learnedFromSettings(Settings s) => {
  'glossary': s.glossary,
  'learnedTerms': s.learnedTerms,
  'knownPeople': s.knownPeople,
  'lessons': s.lessons,
  'learnedFixes': s.learnedFixes,
  'termMeanings': s.termMeanings,
  'termPairs': s.termPairs,
  'aiPrompts': s.aiPrompts,
  'myContext': s.myContext.toJson(),
};

Future<void> applyLearned(Settings s, Map<String, dynamic> j) async {
  List<String> list(String k) => [
    for (final v in (j[k] as List?) ?? const []) '$v',
  ];
  Map<String, String> map(String k) => {
    for (final e in ((j[k] as Map?) ?? const {}).entries)
      '${e.key}': '${e.value}',
  };
  if ('${j['glossary'] ?? ''}' != s.glossary) {
    await s.set('glossary', '${j['glossary'] ?? ''}');
  }
  if (j['myContext'] is Map) {
    await s.setMyContext(MyContext.fromJson(j['myContext']));
  }
  await s.setLearnedTerms(list('learnedTerms'));
  await s.setKnownPeople(list('knownPeople'));
  await s.setLessons(list('lessons'));
  await s.setLearnedFixes(map('learnedFixes'));
  await s.setTermMeanings(map('termMeanings'));
  if (j.containsKey('aiPrompts')) await s.setAiPrompts(map('aiPrompts'));
  // Written by an older version of the app: it knows no pairs.
  if (j.containsKey('termPairs')) await s.setTermPairs(list('termPairs'));
}

/// Writes the files that only exist for the backup: learned.json and a
/// readable report.md next to each analysed meeting.
Future<void> prepareBackupFiles(Directory docs) async {
  // The file mirrors this phone's settings; the other phone's additions
  // come in through the merge step.
  final lf = File('${docs.path}/$learnedFile');
  final text = jsonEncode(learnedFromSettings(Settings.instance));
  if (!await lf.exists() || await lf.readAsString() != text) {
    await lf.writeAsString(text);
  }
  final mdir = Directory('${docs.path}/meetings');
  if (!await mdir.exists()) return;
  await for (final d in mdir.list()) {
    if (d is! Directory) continue;
    final mj = File('${d.path}/meeting.json');
    if (!await mj.exists()) continue;
    final rep = File('${d.path}/report.md');
    if (await rep.exists() &&
        !(await rep.lastModified()).isBefore(await mj.lastModified())) {
      continue;
    }
    try {
      final m = Meeting.fromJson(
        jsonDecode(await mj.readAsString()) as Map<String, dynamic>,
      );
      if (m.analysis == null && m.segments.isEmpty) continue;
      await rep.writeAsString(meetingMarkdown(m));
    } catch (_) {}
  }
}

/// Meetings being recorded or processed, which a backup must leave alone.
Set<String> busyMeetingIds() => {
  ...Pipeline.instance.running.keys,
  ?RecordScreen.activeId,
};

/// Every file of the app's data that belongs in a backup, by relative path.
Future<Map<String, LocalInfo>> scanBackupFiles(
  Directory docs, {
  Set<String>? busy,
}) async {
  busy ??= busyMeetingIds();
  final out = <String, LocalInfo>{};
  await for (final e in docs.list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final rel = e.path.substring(docs.path.length + 1).replaceAll('\\', '/');
    if (!shouldSync(rel, busyMeetings: busy)) continue;
    final st = await e.stat();
    out[rel] = LocalInfo(st.modified.millisecondsSinceEpoch, st.size);
  }
  return out;
}

class SyncService extends ChangeNotifier {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const _scopeFile = 'https://www.googleapis.com/auth/drive.file';
  static const _scopeHidden = 'https://www.googleapis.com/auth/drive.appdata';

  late SharedPreferences _prefs;
  bool _ready = false;
  bool _signInReady = false;

  /// Signed-in Google account, or empty.
  String email = '';

  /// folder: a visible "MeetNote" folder in My Drive; hidden: the app's
  /// private Drive space, which the user cannot browse.
  String mode = 'folder';

  /// Sync on app start and after each meeting is processed.
  bool auto = true;

  /// Sync automatically only on Wi-Fi (audio files are large).
  bool wifiOnly = true;

  DateTime? lastSync;
  String? lastError;

  bool running = false;

  /// Progress text while running, e.g. "12/40".
  String progress = '';

  /// Counts of the last run.
  int uploaded = 0, downloaded = 0, removed = 0;

  /// Meetings edited on both phones in the last sync, waiting for the user
  /// to choose a copy (shown in the list and on the meeting).
  int conflicts = 0;

  String? _token;

  bool get connected => email.isNotEmpty;
  String get _scope => mode == 'hidden' ? _scopeHidden : _scopeFile;

  Future<void> init() async {
    if (_ready) return;
    _prefs = await SharedPreferences.getInstance();
    email = _prefs.getString('driveEmail') ?? '';
    mode = _prefs.getString('driveMode') ?? mode;
    auto = _prefs.getBool('driveAuto') ?? auto;
    wifiOnly = _prefs.getBool('driveWifiOnly') ?? wifiOnly;
    final ls = _prefs.getString('driveLastSync');
    lastSync = ls == null ? null : DateTime.tryParse(ls);
    lastError = _prefs.getString('driveLastError');
    _ready = true;
    Pipeline.instance.addListener(_onPipeline);
    notifyListeners();
  }

  int _wasRunning = 0;
  void _onPipeline() {
    final n = Pipeline.instance.running.length;
    // A meeting finished processing.
    if (n < _wasRunning && n == 0) autoSync();
    _wasRunning = n;
  }

  Future<void> _ensureSignIn() async {
    if (_signInReady) return;
    await GoogleSignIn.instance.initialize();
    _signInReady = true;
  }

  /// Asks the user to pick a Google account and allow Drive access.
  Future<void> connect(String newMode) async {
    await init();
    mode = newMode;
    if (_desktopAuth) {
      try {
        _token = await DesktopGoogleAuth.instance.signIn(_scope);
      } on DesktopAuthException catch (e) {
        throw DriveSetupException(switch (e.code) {
          'canceled' => DriveSetupProblem.canceled,
          'not_setup' => DriveSetupProblem.notSetUp,
          _ => throw Exception(e.toString()),
        }, e.detail);
      }
      await _finishConnect();
      return;
    }
    await _ensureSignIn();
    final GoogleSignInClientAuthorization authz;
    try {
      authz = await GoogleSignIn.instance.authorizationClient.authorizeScopes([
        _scope,
      ]);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const DriveSetupException(DriveSetupProblem.canceled);
      }
      // Without an OAuth client for this app in Google Cloud, Google answers
      // with a configuration error (often "10: DEVELOPER_ERROR").
      throw DriveSetupException(DriveSetupProblem.notSetUp, '$e');
    }
    _token = authz.accessToken;
    await _finishConnect();
  }

  Future<void> _finishConnect() async {
    final client = _client();
    final mail = await client.email();
    email = mail;
    await _prefs.setString('driveEmail', email);
    await _prefs.setString('driveMode', mode);
    notifyListeners();
  }

  Future<void> disconnect() async {
    await init();
    try {
      if (_desktopAuth) {
        await DesktopGoogleAuth.instance.signOut();
      } else {
        await _ensureSignIn();
        await GoogleSignIn.instance.disconnect();
      }
    } catch (_) {}
    _token = null;
    email = '';
    await _prefs.remove('driveEmail');
    notifyListeners();
  }

  Future<void> setAuto(bool v) async {
    auto = v;
    await _prefs.setBool('driveAuto', v);
    notifyListeners();
  }

  Future<void> setWifiOnly(bool v) async {
    wifiOnly = v;
    await _prefs.setBool('driveWifiOnly', v);
    notifyListeners();
  }

  Future<String> _getToken() async {
    if (_desktopAuth) return DesktopGoogleAuth.instance.accessToken();
    if (_token != null) return _token!;
    await _ensureSignIn();
    final a = await GoogleSignIn.instance.authorizationClient
        .authorizationForScopes([_scope]);
    if (a == null) throw Exception('drive_signin_needed');
    return _token = a.accessToken;
  }

  Future<String?> _refreshToken() async {
    if (_desktopAuth) {
      try {
        return await DesktopGoogleAuth.instance.accessToken(force: true);
      } catch (_) {
        return null;
      }
    }
    final old = _token;
    _token = null;
    if (old != null) {
      try {
        await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
          accessToken: old,
        );
      } catch (_) {}
    }
    try {
      return await _getToken();
    } catch (_) {
      return null;
    }
  }

  DriveClient _client() => DriveClient(
    token: _getToken,
    refresh: _refreshToken,
    hidden: mode == 'hidden',
  );

  /// Syncs when automatic sync is on and the network allows it.
  Future<void> autoSync() async {
    await init();
    if (!auto || !connected || running) return;
    if (wifiOnly) {
      final c = await Connectivity().checkConnectivity();
      if (!c.contains(ConnectivityResult.wifi) &&
          !c.contains(ConnectivityResult.ethernet)) {
        return;
      }
    }
    await sync();
  }

  /// Audio files (paths like meetings/ID/audio.m4a) removed from this
  /// device to free space after they were backed up; Drive keeps them.
  Set<String> get offloaded =>
      (_ready ? _prefs.getStringList('offloadedAudio') : null)?.toSet() ??
      const {};

  Future<void> _setOffloaded(Set<String> v) async {
    await _prefs.setStringList('offloadedAudio', v.toList()..sort());
    notifyListeners();
  }

  /// Whether [m]'s audio was removed from this device and is on Drive.
  bool isOffloaded(Meeting m) =>
      offloaded.contains('meetings/${m.id}/${m.audioFile}');

  /// Removes from this device the audio of processed meetings older than
  /// [days] days whose current version is on Drive. Returns bytes freed.
  Future<int> offloadAudio(int days) async {
    await init();
    if (!connected) return 0;
    final docs = await appDocumentsDir();
    final state = await _loadState();
    final busy = busyMeetingIds();
    final cutoff = DateTime.now().subtract(Duration(days: days));
    final kept = {...offloaded};
    var freed = 0;
    for (final m in await MeetingStore.instance.list()) {
      if (busy.contains(m.id) || m.status != MeetingStatus.done) continue;
      // Open on screen: the player may be playing (or, on Windows, holding)
      // this very file.
      if (MeetingScreen.openIds.contains(m.id)) continue;
      if (m.createdAt.isAfter(cutoff)) continue;
      final rel = 'meetings/${m.id}/${m.audioFile}';
      final f = File('${docs.path}/$rel');
      final entry = state[rel];
      if (entry == null || !await f.exists()) continue;
      final st = await f.stat();
      // Only a file whose latest version reached Drive.
      if (st.modified.millisecondsSinceEpoch != entry.mtime) continue;
      try {
        await f.delete();
      } on FileSystemException catch (e) {
        // Held by another program (Windows): try again next time, and go
        // on with the other meetings.
        debugPrint('offload skipped $rel: $e');
        continue;
      }
      kept.add(rel);
      freed += st.size;
    }
    if (kept.length != offloaded.length) await _setOffloaded(kept);
    return freed;
  }

  /// Downloads [m]'s offloaded audio from Drive back to this device.
  Future<void> restoreAudio(Meeting m) async {
    await init();
    final rel = 'meetings/${m.id}/${m.audioFile}';
    final entry = (await _loadState())[rel];
    if (entry == null) throw Exception('drive_audio_missing');
    final docs = await appDocumentsDir();
    final f = File('${docs.path}/$rel');
    final tmp = File('${f.path}.part');
    await _client().download(entry.id, tmp);
    await tmp.rename(f.path);
    try {
      await f.setLastModified(DateTime.fromMillisecondsSinceEpoch(entry.mtime));
    } catch (_) {}
    await _setOffloaded({...offloaded}..remove(rel));
  }

  /// learned.json as it was after the last sync (see [mergeLearned]).
  Map<String, dynamic>? _learnedBase() {
    try {
      return jsonDecode(_prefs.getString('driveLearnedBase')!)
          as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _setLearnedBase(String text) =>
      _prefs.setString('driveLearnedBase', text);

  /// preps.json as it was after the last sync (see [mergePreps]).
  String? _prepsBase() {
    final text = _prefs.getString('drivePrepsBase');
    try {
      return text != null && jsonDecode(text) is List ? text : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _setPrepsBase(String text) =>
      _prefs.setString('drivePrepsBase', text);

  Future<File> _stateFile() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/sync_state_$mode.json');
  }

  /// The name of the data folder [docs] (see [folderMark]).
  Future<String> _folderId(Directory docs) async {
    final f = File('${docs.path}/$folderMark');
    if (await f.exists()) {
      final id = (await f.readAsString()).trim();
      if (id.isNotEmpty) return id;
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    await f.writeAsString(id, flush: true);
    return id;
  }

  /// What both sides looked like after the last sync, or nothing when that
  /// was with another account or another data folder: with a different
  /// (perhaps empty) folder, files not in it are not files the user deleted.
  Future<Map<String, SyncEntry>> _loadState() async {
    try {
      final docs = await appDocumentsDir();
      final j = jsonDecode(await (await _stateFile()).readAsString()) as Map;
      if (j['email'] != email) return {};
      final folder = j['folder'];
      if (folder == null) {
        // Written before folders were named: the same folder still holds
        // at least one of its meetings.
        final paths = [
          for (final p in ((j['files'] as Map?) ?? const {}).keys)
            if (isMeetingJson('$p')) '$p',
        ];
        var known = paths.isEmpty;
        for (final p in paths) {
          if (known) break;
          known = await File('${docs.path}/$p').exists();
        }
        if (!known) return {};
      } else if (folder != await _folderId(docs)) {
        return {};
      }
      return {
        for (final e in ((j['files'] as Map?) ?? const {}).entries)
          '${e.key}': SyncEntry.fromJson(Map<String, dynamic>.from(e.value)),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveState(Map<String, SyncEntry> s) async {
    final f = await _stateFile();
    await writeFileSafely(
      f,
      jsonEncode({
        'email': email,
        'folder': await _folderId(await appDocumentsDir()),
        'files': {for (final e in s.entries) e.key: e.value.toJson()},
      }),
    );
  }

  /// Runs one full two-way sync. Safe to call again while running.
  Future<void> sync() async {
    await init();
    if (running || !connected) return;
    running = true;
    progress = '';
    uploaded = downloaded = removed = conflicts = 0;
    notifyListeners();
    await KeepAlive.instance.beginProcessing(
      title: t('drive_syncing'),
      text: email,
    );
    try {
      await _syncOnce();
      lastSync = DateTime.now();
      lastError = null;
      await _prefs.setString('driveLastSync', lastSync!.toIso8601String());
      await _prefs.remove('driveLastError');
    } catch (e) {
      lastError = redactSecrets('$e');
      debugPrint('sync failed: $e');
      await _prefs.setString('driveLastError', lastError!);
    } finally {
      running = false;
      progress = '';
      notifyListeners();
      await KeepAlive.instance.endProcessing();
    }
  }

  Future<void> _syncOnce() async {
    final docs = await appDocumentsDir();
    final client = _client();
    await prepareBackupFiles(docs);

    // Drive side: folders by path, files by path.
    final all = await client.listAll();
    final folders = <String, String>{};
    final remote = <String, DriveFile>{};
    for (final f in all) {
      final p = f.path;
      if (p == null) continue;
      if (f.isFolder) {
        folders[p] = f.id;
      } else {
        remote[p] = f;
      }
    }
    if (mode == 'hidden') {
      folders[''] = 'appDataFolder';
    } else if (!folders.containsKey('')) {
      final root = await client.createFolder('MeetNote', props: {'path': ''});
      folders[''] = root.id;
    }

    Future<String> folderFor(String relPath) async {
      final i = relPath.lastIndexOf('/');
      final dir = i < 0 ? '' : relPath.substring(0, i);
      if (folders.containsKey(dir)) return folders[dir]!;
      final parent = await folderFor(dir);
      final name = dir.substring(dir.lastIndexOf('/') + 1);
      final f = await client.createFolder(
        name,
        parent: parent,
        props: {'path': dir},
      );
      return folders[dir] = f.id;
    }

    final busy = busyMeetingIds();
    final local = await scanBackupFiles(docs, busy: busy);
    final state = await _loadState();
    // Nothing known about this folder: audio removed from another one to
    // free space is not in this one's plan.
    if (state.isEmpty && offloaded.isNotEmpty) await _setOffloaded({});
    final kept = offloaded;
    final trashed = await MeetingStore.instance.trashedIds();
    final learnedBase = state.containsKey(learnedFile) ? _learnedBase() : null;
    final prepsBase = state.containsKey(PrepStore.syncPath)
        ? _prepsBase()
        : null;
    final plan = planSync(
      local: local,
      remote: remote,
      state: state,
      offloaded: await _keptOnDrive(docs, kept, trashed, state.keys),
      busyMeetings: busy,
      conflicts: {
        for (final id in await MeetingStore.instance.conflictIds())
          'meetings/$id/meeting.json',
      },
    );
    final work = plan.where((a) => a.op != SyncOp.forget).toList();
    // Meetings deleted on another device: they go to the trash here, whole.
    final gone = {
      for (final a in work)
        if (a.op == SyncOp.deleteLocal && isMeetingJson(a.path))
          a.path.split('/')[1],
    };
    final toTrash = <String, bool>{};
    var done = 0;
    var learnedChanged = false;

    // [mtime] is the time of the very version that was sent or received: an
    // edit made meanwhile has a newer one, so the next sync sends it.
    void remember(String path, DriveFile r, int mtime) {
      state[path] = SyncEntry(r.id, mtime, r.modifiedTime ?? '');
    }

    /// Whether [path] here is still what the plan was made from, so it may
    /// be replaced or deleted. If not, or while its meeting is recorded,
    /// processed or open on screen, it is left for the next sync.
    Future<bool> unchanged(String path) async {
      final parts = path.split('/');
      if (parts.length > 2 &&
          parts.first == 'meetings' &&
          (busyMeetingIds().contains(parts[1]) ||
              MeetingScreen.openIds.contains(parts[1]))) {
        return false;
      }
      final st = await File('${docs.path}/$path').stat();
      final was = local[path];
      if (st.type == FileSystemEntityType.notFound) return was == null;
      return was != null &&
          was.mtime == st.modified.millisecondsSinceEpoch &&
          was.size == st.size;
    }

    /// Moves a meeting deleted elsewhere to the trash, once. False when it
    /// is in use or changed meanwhile: left for the next sync.
    Future<bool> trashMeeting(String id) async {
      final before = toTrash[id];
      if (before != null) return before;
      for (final p in local.keys) {
        if (_inMeeting(p, {id}) && !await unchanged(p)) {
          return toTrash[id] = false;
        }
      }
      try {
        await MeetingStore.instance.trash(id, bySync: true);
        return toTrash[id] = true;
      } on FileSystemException catch (e) {
        debugPrint('sync: $id not moved to the trash: $e');
        return toTrash[id] = false;
      }
    }

    Future<void> push(String path, {String? id}) async {
      final f = File('${docs.path}/$path');
      final st = await f.stat();
      final preps = path == PrepStore.syncPath ? await f.readAsString() : null;
      final r = await client.upload(
        f,
        id: id,
        name: path.substring(path.lastIndexOf('/') + 1),
        parent: await folderFor(path),
        props: {'path': path, 'mtime': '${st.modified.millisecondsSinceEpoch}'},
      );
      uploaded++;
      remember(path, r, st.modified.millisecondsSinceEpoch);
      if (path == learnedFile) await _setLearnedBase(await f.readAsString());
      if (preps != null) await _setPrepsBase(preps);
    }

    Future<bool> pull(String path, DriveFile r) async {
      if (!await unchanged(path)) return false;
      final f = File('${docs.path}/$path');
      // Beside the file first: it may be edited while this downloads.
      final got = File('${f.path}.sync.tmp');
      await client.download(r.id, got);
      final m = _remoteMtime(r);
      if (m > 0) {
        try {
          await got.setLastModified(DateTime.fromMillisecondsSinceEpoch(m));
        } catch (_) {}
      }
      final mtime = (await got.lastModified()).millisecondsSinceEpoch;
      final done = await withFileLock(f.path, () async {
        if (!await unchanged(path)) return false;
        await got.rename(f.path);
        return true;
      });
      if (!done) {
        await got.delete();
        return false;
      }
      if (isMeetingJson(path)) {
        MeetingStore.instance.restored(path.split('/')[1]);
      }
      downloaded++;
      remember(path, r, mtime);
      return true;
    }

    for (final a in plan.where((a) => a.op == SyncOp.forget)) {
      state.remove(a.path);
    }
    for (final a in work) {
      done++;
      progress = '$done/${work.length}';
      notifyListeners();
      final path = a.path;
      if (_inMeeting(path, gone)) {
        if (a.op == SyncOp.deleteLocal &&
            await trashMeeting(path.split('/')[1])) {
          state.remove(path);
          removed++;
        }
        continue;
      }
      switch (a.op) {
        case SyncOp.upload:
          // Gone from Drive: a new file, since writing to the old one would
          // leave it in Drive's trash.
          await push(path, id: a.remote?.id);
        case SyncOp.download:
          if (!await pull(path, a.remote!)) continue;
          // Read again at once: a save of the older copy in memory would
          // undo what was just received.
          if (path.startsWith('people/')) await PeopleStore.instance.reload();
          if (path == ProjectStore.fileName) {
            await ProjectStore.instance.load(force: true);
          }
          if (path == PrepStore.syncPath) {
            await _setPrepsBase(
              await File('${docs.path}/$path').readAsString(),
            );
            await PrepStore.instance.reload();
          }
          if (path == learnedFile) learnedChanged = true;
        case SyncOp.merge:
          final mine = File('${docs.path}/$path');
          final theirs = File('${docs.path}/$path.remote.tmp');
          await client.download(a.remote!.id, theirs);
          final got = await theirs.readAsString();
          await theirs.delete();
          await writeFileSafely(
            mine,
            mergeFile(
              path,
              await mine.readAsString(),
              got,
              base: path == PrepStore.syncPath
                  ? prepsBase
                  : learnedBase == null
                  ? null
                  : jsonEncode(learnedBase),
            ),
          );
          if (path == ProjectStore.fileName) {
            await ProjectStore.instance.load(force: true);
          }
          if (path == PrepStore.syncPath) await PrepStore.instance.reload();
          await push(path, id: a.remote!.id);
          downloaded++;
          if (path == learnedFile) learnedChanged = true;
        case SyncOp.deleteLocal:
          if (!await unchanged(path)) continue;
          final f = File('${docs.path}/$path');
          // Its meeting is still there and uses it: the deletion on the
          // other device is only half done. Kept, so that the recording
          // goes to the trash with its meeting.
          if (await _isMeetingAudio(f)) continue;
          if (await f.exists()) await f.delete();
          await _pruneEmptyDirs(docs, f.parent);
          state.remove(path);
          removed++;
          if (path.startsWith('people/')) await PeopleStore.instance.reload();
          if (path == PrepStore.syncPath) await PrepStore.instance.reload();
        case SyncOp.deleteRemote:
          try {
            await client.remove(a.remote!.id);
          } on DriveException catch (e) {
            if (e.status != 404) rethrow;
          }
          state.remove(path);
          removed++;
        case SyncOp.conflict:
          // The other phone's copy goes beside this one. The state takes
          // Drive's new version but keeps this phone's old time, so once
          // the user has chosen, the chosen copy is uploaded.
          await client.download(
            a.remote!.id,
            File('${docs.path}/$path$conflictSuffix'),
          );
          final before = state[path];
          state[path] = SyncEntry(
            a.remote!.id,
            before?.mtime ?? 0,
            a.remote!.modifiedTime ?? '',
          );
          conflicts++;
        case SyncOp.record:
          remember(path, a.remote!, local[path]!.mtime);
        case SyncOp.forget:
          break;
      }
      // Save progress, so a cut connection does not redo finished files.
      if (done % 20 == 0) await _saveState(state);
    }
    await _saveState(state);
    // Audio whose Drive copy is gone (meeting deleted) is no longer offloaded.
    final stillKept = kept.where(state.containsKey).toSet();
    if (stillKept.length != kept.length) await _setOffloaded(stillKept);
    if (Settings.instance.audioKeepDays > 0) {
      try {
        await offloadAudio(Settings.instance.audioKeepDays);
      } catch (e) {
        debugPrint('offload failed: $e');
      }
    }

    await MeetingStore.instance.tidyTrash();

    // Folders left empty on Drive (a deleted meeting).
    final live = {for (final p in state.keys) p};
    for (final e in folders.entries) {
      if (e.key.isEmpty || e.value == 'appDataFolder') continue;
      if (!live.any((p) => p.startsWith('${e.key}/'))) {
        try {
          await client.remove(e.value);
        } catch (_) {}
      }
    }

    if (learnedChanged) {
      final lf = File('${docs.path}/$learnedFile');
      try {
        final text = await lf.readAsString();
        await applyLearned(
          Settings.instance,
          mergeLearned(
            learnedFromSettings(Settings.instance),
            jsonDecode(text) as Map<String, dynamic>,
            base: learnedBase,
          ),
        );
        await _setLearnedBase(text);
      } catch (_) {}
    }
  }

  /// Whether [f] is the recording its meeting plays.
  Future<bool> _isMeetingAudio(File f) async {
    final json = File('${f.parent.path}/meeting.json');
    if (!await json.exists()) return false;
    try {
      final m = Meeting.fromJson(
        jsonDecode(await readFileSafely(json)) as Map<String, dynamic>,
      );
      return m.audioFile == f.uri.pathSegments.last;
    } catch (_) {
      return false;
    }
  }

  /// Files missing here that Drive must keep: audio removed to free space,
  /// as long as its meeting is in the list or the trash, and what is left of
  /// a meeting in the trash that another device deleted (that device may
  /// restore it, and removes it when its own trash is emptied).
  Future<Set<String>> _keptOnDrive(
    Directory docs,
    Set<String> offloaded,
    Map<String, bool> trashed,
    Iterable<String> known,
  ) async {
    final out = <String>{};
    for (final p in offloaded) {
      final id = p.split('/')[1];
      if (trashed.containsKey(id) ||
          await File('${docs.path}/meetings/$id/meeting.json').exists()) {
        out.add(p);
      }
    }
    final elsewhere = {
      for (final e in trashed.entries)
        if (e.value) e.key,
    };
    return out..addAll(known.where((p) => _inMeeting(p, elsewhere)));
  }

  Future<void> _pruneEmptyDirs(Directory root, Directory d) async {
    var cur = d;
    while (cur.path.length > root.path.length) {
      if (await cur.exists() && await cur.list().isEmpty) {
        await cur.delete();
      } else {
        break;
      }
      cur = cur.parent;
    }
  }
}
