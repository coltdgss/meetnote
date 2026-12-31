import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'drive_net.dart';
import 'models.dart';
import 'native.dart';
import 'recording_now.dart';
import 'settings.dart';
import 'stats.dart';
import 'store.dart';
import 'words.dart';

/// Copies meetings to the user's own Google Drive, into a folder called
/// "MeetNote Lite" that they can see and delete. Nothing goes to a server of
/// ours. The app only gets the "drive.file" permission, so it can see the
/// files it made and nothing else in their Drive.
///
/// Only new or changed files are sent. A meeting deleted on the phone stays
/// on Drive, and one deleted on Drive is sent again from the phone.

enum BackupStatus { off, idle, running, done, waitingWifi, needsSignIn, full, failed }

@immutable
class BackupProgress {
  const BackupProgress(this.status, {this.done = 0, this.total = 0, this.restored = 0});
  final BackupStatus status;
  final int done;
  final int total;
  final int restored;
}

/// Asks Google for access to the user's Drive. No Google sign-in for the
/// app itself: only the Drive permission.
class DriveAuth {
  static const scopes = [DriveApi.scope];
  static const _webClient = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static bool _ready = false;
  static String? _token;

  static Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: _webClient.isEmpty ? null : _webClient,
    );
    _ready = true;
  }

  /// A Drive token, asking the user only when [ask] is true.
  static Future<String?> token({bool ask = false}) async {
    await _init();
    final c = GoogleSignIn.instance.authorizationClient;
    final a = await c.authorizationForScopes(scopes) ?? (ask ? await c.authorizeScopes(scopes) : null);
    return _token = a?.accessToken;
  }

  /// Drops a token Drive refused, so the next one is fresh.
  static Future<void> forget() async {
    final t = _token;
    _token = null;
    if (t != null) {
      try {
        await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(accessToken: t);
      } catch (_) {}
    }
  }

  /// Takes the permission back. The copies already on Drive stay there.
  static Future<void> disconnect() async {
    await forget();
    try {
      await _init();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
  }
}

/// What was sent, so only changes go next time. Kept on the phone only.
class BackupState {
  BackupState({this.rootId, Map<String, MeetingCopy>? meetings})
      : meetings = meetings ?? {};
  String? rootId;
  final Map<String, MeetingCopy> meetings;

  factory BackupState.fromJson(Map<String, dynamic> j) => BackupState(
        rootId: j['root'] as String?,
        meetings: {
          for (final e in ((j['meetings'] as Map?) ?? const {}).entries)
            '${e.key}': MeetingCopy.fromJson(e.value as Map<String, dynamic>),
        },
      );

  Map<String, dynamic> toJson() => {
        'root': rootId,
        'meetings': {for (final e in meetings.entries) e.key: e.value.toJson()},
      };
}

class MeetingCopy {
  MeetingCopy(this.folderId, this.name, {this.audioId, Map<String, SentFile>? files})
      : files = files ?? {};
  String folderId;
  String name;
  String? audioId;

  /// By path inside the meeting folder, e.g. "audio/part-001.wav".
  final Map<String, SentFile> files;

  factory MeetingCopy.fromJson(Map<String, dynamic> j) => MeetingCopy(
        j['folder'] as String,
        j['name'] as String? ?? '',
        audioId: j['audio'] as String?,
        files: {
          for (final e in ((j['files'] as Map?) ?? const {}).entries)
            '${e.key}': SentFile.fromJson(e.value as Map<String, dynamic>),
        },
      );

  Map<String, dynamic> toJson() => {
        'folder': folderId,
        'name': name,
        'audio': audioId,
        'files': {for (final e in files.entries) e.key: e.value.toJson()},
      };
}

class SentFile {
  const SentFile(this.id, this.size, this.modified);
  final String id;
  final int size;
  final int modified;

  factory SentFile.fromJson(Map<String, dynamic> j) =>
      SentFile(j['id'] as String, j['size'] as int? ?? -1, j['mod'] as int? ?? -1);
  Map<String, dynamic> toJson() => {'id': id, 'size': size, 'mod': modified};
}

/// A file of a meeting that is copied, by its path inside the folder.
@visibleForTesting
List<String> filesToCopy(String folder, {required bool audio}) {
  final out = <String>[];
  final d = Directory(folder);
  if (!d.existsSync()) return out;
  for (final f in d.listSync().whereType<File>()) {
    final n = f.uri.pathSegments.last;
    if (n == 'meeting.json' || (n.startsWith('transcript') && n.endsWith('.json'))) out.add(n);
  }
  if (audio) {
    final a = Directory('$folder/audio');
    if (a.existsSync()) {
      for (final f in a.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (n.endsWith('.wav')) out.add('audio/$n');
      }
    }
  }
  out.sort();
  return out;
}

/// A name from Drive that is safe to use as a file or folder name here.
@visibleForTesting
bool safeName(String n) =>
    n.isNotEmpty && n.length <= 160 && !n.startsWith('.') && RegExp(r'^[^/\\:*?"<>|\x00-\x1f]+$').hasMatch(n);

/// A file name inside a meeting folder that restore may write.
@visibleForTesting
bool restorable(String n) =>
    n == 'meeting.json' || RegExp(r'^transcript[A-Za-z0-9._-]{0,40}\.json$').hasMatch(n);

/// A recording part that restore may write into "audio".
@visibleForTesting
bool restorableAudio(String n) => RegExp(r'^[A-Za-z0-9_-]{1,60}\.wav$').hasMatch(n);

class Backup {
  Backup({DriveApi Function(String token)? api, Future<String?> Function()? token, Future<bool> Function()? unmetered})
      : _api = api ?? ((t) => DriveApi(t)),
        _token = token ?? (() => DriveAuth.token()),
        _unmetered = unmetered ?? Native.unmetered;

  static final Backup i = Backup();

  static const rootName = 'MeetNote Lite';
  static const rootTag = 'root';

  final DriveApi Function(String token) _api;
  final Future<String?> Function() _token;
  final Future<bool> Function() _unmetered;

  final progress = ValueNotifier(const BackupProgress(BackupStatus.idle));
  bool _running = false;
  bool _again = false;

  String get _statePath => '${Store.i.root}/backup_state.json';

  Future<BackupState> _load() async {
    try {
      final f = File(_statePath);
      if (await f.exists()) {
        return BackupState.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
      }
    } catch (_) {}
    return BackupState();
  }

  Future<void> _save(BackupState s) async {
    final f = File(_statePath);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()), flush: true);
    await tmp.rename(f.path);
  }

  /// Forgets what was sent, when the user disconnects.
  Future<void> reset() async {
    final f = File(_statePath);
    if (await f.exists()) await f.delete();
    progress.value = const BackupProgress(BackupStatus.off);
  }

  /// Sends what changed. [restore] also brings back meetings that are on
  /// Drive but not on this phone. Does nothing when backup is off, unless
  /// [force] (the "back up now" button, which also ignores Wi-Fi only).
  Future<BackupStatus> run({bool restore = false, bool force = false}) async {
    if (!Settings.backupOn && !force) return BackupStatus.off;
    if (_running) {
      _again = true;
      return BackupStatus.running;
    }
    _running = true;
    try {
      BackupStatus last;
      do {
        _again = false;
        last = await _run(restore: restore, force: force);
      } while (_again);
      return last;
    } finally {
      _running = false;
    }
  }

  Future<BackupStatus> _run({required bool restore, required bool force}) async {
    void set(BackupStatus s, {int done = 0, int total = 0, int restored = 0}) =>
        progress.value = BackupProgress(s, done: done, total: total, restored: restored);

    if (!force && Settings.backupWifiOnly && !await _unmetered()) {
      set(BackupStatus.waitingWifi);
      return BackupStatus.waitingWifi;
    }
    var token = await _token();
    if (token == null) {
      set(BackupStatus.needsSignIn);
      return BackupStatus.needsSignIn;
    }
    set(BackupStatus.running);
    for (var attempt = 0;; attempt++) {
      final api = _api(token!);
      try {
        final r = await _copy(api, restore: restore, onProgress: (d, t, n) => set(BackupStatus.running, done: d, total: t, restored: n));
        await Settings.setBackupLast(DateTime.now().toIso8601String());
        set(BackupStatus.done, done: r.$1, total: r.$1, restored: r.$2);
        return BackupStatus.done;
      } on DriveError catch (e) {
        if (e.needsSignIn && attempt == 0) {
          await DriveAuth.forget();
          token = await _token();
          if (token != null) continue;
        }
        final s = e.needsSignIn ? BackupStatus.needsSignIn : e.full ? BackupStatus.full : BackupStatus.failed;
        if (s == BackupStatus.failed) await Stats.error('backup', e);
        set(s);
        return s;
      } catch (e) {
        await Stats.error('backup', e);
        set(BackupStatus.failed);
        return BackupStatus.failed;
      } finally {
        api.close();
      }
    }
  }

  /// Returns (files sent, meetings brought back).
  Future<(int, int)> _copy(
    DriveApi api, {
    required bool restore,
    required void Function(int done, int total, int restored) onProgress,
  }) async {
    final state = await _load();
    if (Settings.backupAccount.isEmpty) {
      await Settings.setBackupAccount(await api.accountEmail());
    }

    // The top folder: the one we know, else one we made before (a new
    // phone, a reinstall), else a new one.
    var rootId = state.rootId;
    if (rootId != null && !await _exists(api, rootId)) rootId = null;
    if (rootId == null) {
      rootId = (await api.findRoot(rootTag))?.id ??
          await api.createFolder(rootName, tags: const {'meetnote': rootTag});
      state.rootId = rootId;
      state.meetings.clear();
      await _save(state);
    }
    final onDrive = await api.list(rootId);
    // A meeting folder the user deleted on Drive is sent again whole.
    final folders = {for (final f in onDrive) if (f.isFolder) f.id};
    state.meetings.removeWhere((_, c) => !folders.contains(c.folderId));

    var restored = 0;
    final here = [...await Store.i.list(), ...await Store.i.list(trash: true)];
    if (restore) {
      final known = {for (final m in here) m.id};
      for (final f in onDrive) {
        final id = f.tags['meetnoteId'];
        if (!f.isFolder || id == null || known.contains(id) || !safeName(f.name)) continue;
        if (await _restore(api, f, id, state)) restored++;
        onProgress(0, 0, restored);
      }
      await _restoreWords(api, onDrive);
    }

    // Meetings on the phone (not in the trash, not being recorded).
    final meetings = await Store.i.list();
    final ids = {for (final f in onDrive) if (f.isFolder && f.tags['meetnoteId'] != null) f.tags['meetnoteId']!: f};
    final work = <(Meeting, String)>[];
    for (final m in meetings) {
      if (_busy(m)) continue;
      final found = ids[m.id];
      if (state.meetings[m.id] == null && found != null) {
        state.meetings[m.id] = await _adopt(api, m, found);
      }
      for (final p in filesToCopy(m.folder, audio: Settings.backupAudio)) {
        final f = File('${m.folder}/$p');
        final st = f.statSync();
        final sent = state.meetings[m.id]?.files[p];
        if (sent != null && sent.size == st.size && sent.modified == st.modified.millisecondsSinceEpoch) continue;
        work.add((m, p));
      }
    }
    var done = 0;
    onProgress(done, work.length, restored);
    for (final (m, p) in work) {
      final copy = await _folderFor(api, m, rootId, state, ids[m.id]);
      String parent = copy.folderId;
      if (p.startsWith('audio/')) {
        copy.audioId ??= await api.createFolder('audio', parent: copy.folderId);
        parent = copy.audioId!;
      }
      final f = File('${m.folder}/$p');
      final st = f.statSync();
      final name = p.split('/').last;
      final old = copy.files[p];
      String id;
      try {
        id = await api.upload(f, name, parent, replaceId: old?.id);
      } on DriveError catch (e) {
        if (e.status != 404) rethrow;
        // Deleted on Drive: send it again as a new file, in a new folder if
        // the meeting's folder went too.
        copy.files.remove(p);
        if (!await _exists(api, copy.folderId)) {
          state.meetings.remove(m.id);
          ids.remove(m.id);
          return _copy(api, restore: false, onProgress: onProgress);
        }
        if (p.startsWith('audio/') && !await _exists(api, parent)) {
          copy.audioId = parent = await api.createFolder('audio', parent: copy.folderId);
        }
        id = await api.upload(f, name, parent);
      }
      copy.files[p] = SentFile(id, st.size, st.modified.millisecondsSinceEpoch);
      await _save(state);
      onProgress(++done, work.length, restored);
    }
    await _sendWords(api, rootId, onDrive);
    return (done, restored);
  }

  /// The meeting's folder on Drive, made or renamed as needed.
  Future<MeetingCopy> _folderFor(DriveApi api, Meeting m, String rootId, BackupState state, DriveFile? found) async {
    final name = Directory(m.folder).uri.pathSegments.where((s) => s.isNotEmpty).last;
    var copy = state.meetings[m.id];
    if (copy == null && found != null) copy = await _adopt(api, m, found);
    copy ??= MeetingCopy(
      await api.createFolder(name, parent: rootId, tags: {'meetnoteId': m.id}),
      name,
    );
    if (copy.name != name) {
      await api.rename(copy.folderId, name);
      copy.name = name;
    }
    state.meetings[m.id] = copy;
    return copy;
  }

  /// A folder on Drive for [m] that this phone doesn't know about yet (after
  /// a reinstall): its files are taken as sent when their size matches, and
  /// are replaced, not doubled, when they don't.
  Future<MeetingCopy> _adopt(DriveApi api, Meeting m, DriveFile found) async {
    final copy = MeetingCopy(found.id, found.name);
    void take(String path, DriveFile f) {
      final local = File('${m.folder}/$path');
      final st = local.existsSync() ? local.statSync() : null;
      copy.files[path] = st != null && st.size == f.size
          ? SentFile(f.id, st.size, st.modified.millisecondsSinceEpoch)
          : SentFile(f.id, -1, -1);
    }

    for (final f in await api.list(found.id)) {
      if (f.isFolder && f.name == 'audio') {
        copy.audioId = f.id;
        for (final a in await api.list(f.id)) {
          if (!a.isFolder) take('audio/${a.name}', a);
        }
      } else if (!f.isFolder) {
        take(f.name, f);
      }
    }
    return copy;
  }

  Future<bool> _restore(DriveApi api, DriveFile folder, String id, BackupState state) async {
    final files = await api.list(folder.id);
    if (!files.any((f) => f.name == 'meeting.json')) return false;
    var dir = '${Store.i.meetingsDir}/${folder.name}';
    if (await Directory(dir).exists()) dir = '${dir}_$id';
    final tmp = Directory('$dir.restoring');
    if (await tmp.exists()) await tmp.delete(recursive: true);
    await Directory('${tmp.path}/audio').create(recursive: true);
    final copy = MeetingCopy(folder.id, folder.name);
    final sent = <String, File>{};
    for (final f in files) {
      if (f.isFolder && f.name == 'audio') {
        copy.audioId = f.id;
        if (!Settings.backupAudio) continue;
        for (final a in await api.list(f.id)) {
          if (a.isFolder || !restorableAudio(a.name)) continue;
          final to = File('${tmp.path}/audio/${a.name}');
          await api.download(a.id, to);
          sent['audio/${a.name}'] = to;
          copy.files['audio/${a.name}'] = SentFile(a.id, 0, 0);
        }
      } else if (!f.isFolder && restorable(f.name)) {
        final to = File('${tmp.path}/${f.name}');
        await api.download(f.id, to);
        sent[f.name] = to;
        copy.files[f.name] = SentFile(f.id, 0, 0);
      }
    }
    // Only a meeting that reads back as one is kept.
    try {
      final m = Meeting.fromJson(dir, jsonDecode(await File('${tmp.path}/meeting.json').readAsString()) as Map<String, dynamic>);
      if (m.id != id) throw const FormatException('id');
    } catch (_) {
      await tmp.delete(recursive: true);
      return false;
    }
    await tmp.rename(dir);
    for (final e in sent.entries) {
      final st = File('$dir/${e.key}').statSync();
      final f = copy.files[e.key]!;
      copy.files[e.key] = SentFile(f.id, st.size, st.modified.millisecondsSinceEpoch);
    }
    state.meetings[id] = copy;
    await _save(state);
    return true;
  }

  static const _wordsName = 'words.json';

  Future<void> _sendWords(DriveApi api, String rootId, List<DriveFile> onDrive) async {
    final json = Settings.wordsJson;
    if (json.trim().isEmpty) return;
    final dir = await Directory.systemTemp.createTemp('words');
    try {
      final f = File('${dir.path}/$_wordsName')..writeAsStringSync(json);
      final old = onDrive.where((x) => !x.isFolder && x.name == _wordsName).firstOrNull;
      if (old != null && old.size == f.lengthSync()) return;
      await api.upload(f, _wordsName, rootId, replaceId: old?.id);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  /// The word lists come back only when this phone has none yet.
  Future<void> _restoreWords(DriveApi api, List<DriveFile> onDrive) async {
    if (Settings.wordsJson.trim().isNotEmpty) return;
    final old = onDrive.where((x) => !x.isFolder && x.name == _wordsName).firstOrNull;
    if (old == null) return;
    final dir = await Directory.systemTemp.createTemp('words');
    try {
      final f = File('${dir.path}/$_wordsName');
      await api.download(old.id, f);
      final all = Words.decode(await f.readAsString());
      if (all.isEmpty) return;
      await Settings.setWordsJson(Words.encode(all));
      Words.load();
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<bool> _exists(DriveApi api, String id) async {
    try {
      return await api.exists(id);
    } on DriveError catch (e) {
      if (e.status == 404) return false;
      rethrow;
    }
  }

  static bool _busy(Meeting m) => recordingNow.value == m.id;
}
