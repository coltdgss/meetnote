import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// Meetings live one per folder under `app documents/meetings`. A meeting
/// moved to the trash goes to `app documents/trash` with the time it was
/// moved, and is deleted for good only after 30 days or when the user
/// empties the trash. Nothing else is ever deleted without the user.
class Store {
  Store._(this.root);
  final String root;

  static Store? _i;
  static Store get i => _i!;

  static Future<Store> init() async =>
      initAt((await getApplicationDocumentsDirectory()).path);

  /// [init] with a folder of our choosing (tests).
  static Future<Store> initAt(String root) async {
    final s = Store._(root);
    await Directory(s.meetingsDir).create(recursive: true);
    await Directory(s.trashDir).create(recursive: true);
    _i = s;
    return s;
  }

  String get meetingsDir => '$root/meetings';
  String get trashDir => '$root/trash';
  String get packsDir => '$root/packs';

  static const trashDays = 30;

  // ---- naming ----

  static String _safe(String s) => s
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), '')
      .replaceAll(RegExp(r'\s+'), '-');

  /// `YYYY-MM-DD_HHmm_Name_Project_Duration_Langs`.
  static String folderName(Meeting m) {
    String two(int v) => v.toString().padLeft(2, '0');
    final d = m.created;
    final date = '${d.year}-${two(d.month)}-${two(d.day)}_${two(d.hour)}${two(d.minute)}';
    final mins = (m.durationSec / 60).round();
    final dur = mins >= 60 ? '${mins ~/ 60}h${two(mins % 60)}' : '${mins}m';
    final parts = [
      date,
      if (_safe(m.name).isNotEmpty) _safe(m.name),
      if (_safe(m.project).isNotEmpty) _safe(m.project),
      dur,
      m.languagesUsed.join('-'),
    ];
    final name = parts.join('_');
    return name.length > 120 ? name.substring(0, 120) : name;
  }

  // ---- meetings ----

  Future<Meeting> create({
    required String name,
    required String project,
    required String language,
    String micMode = '',
    bool cleanAudio = true,
  }) async {
    final now = DateTime.now();
    final m = Meeting(
      id: now.microsecondsSinceEpoch.toString(),
      folder: '',
      name: name,
      project: project,
      created: now,
      language: language,
      micMode: micMode,
      cleanAudio: cleanAudio,
    );
    var dir = '$meetingsDir/${folderName(m)}';
    if (await Directory(dir).exists()) dir = '${dir}_${m.id}';
    m.folder = dir;
    await Directory('$dir/audio').create(recursive: true);
    await save(m);
    return m;
  }

  Future<void> save(Meeting m) async {
    final f = File('${m.folder}/meeting.json');
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(m.encode(), flush: true);
    await tmp.rename(f.path);
  }

  /// After recording, the folder gets its final name with the duration.
  Future<void> rename(Meeting m) async {
    final parent = Directory(m.folder).parent.path;
    var target = '$parent/${folderName(m)}';
    if (target == m.folder) return;
    if (await Directory(target).exists()) target = '${target}_${m.id}';
    await Directory(m.folder).rename(target);
    m.folder = target;
    await save(m);
  }

  Future<List<Meeting>> list({bool trash = false}) async {
    final out = <Meeting>[];
    final dir = Directory(trash ? trashDir : meetingsDir);
    if (!await dir.exists()) return out;
    await for (final e in dir.list()) {
      if (e is! Directory) continue;
      final f = File('${e.path}/meeting.json');
      if (!await f.exists()) continue;
      try {
        out.add(Meeting.fromJson(
          e.path,
          jsonDecode(await f.readAsString()) as Map<String, dynamic>,
        ));
      } catch (_) {}
    }
    out.sort((a, b) => b.created.compareTo(a.created));
    return out;
  }

  List<File> audioParts(Meeting m) {
    final d = Directory('${m.folder}/audio');
    if (!d.existsSync()) return [];
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.wav'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  // ---- transcript ----

  String _tPath(Meeting m) => '${m.folder}/transcript.json';
  String _oPath(Meeting m) => '${m.folder}/transcript.original.json';

  Future<List<Segment>> transcript(Meeting m, {bool original = false}) async {
    final f = File(original ? _oPath(m) : _tPath(m));
    if (!await f.exists()) return [];
    final j = jsonDecode(await f.readAsString()) as List;
    return [for (final s in j) Segment.fromJson(s as Map<String, dynamic>)];
  }

  bool hasOriginal(Meeting m) => File(_oPath(m)).existsSync();

  /// Saves the user's edits. The original stays as it was.
  Future<void> saveTranscript(Meeting m, List<Segment> segs) async {
    final f = File(_tPath(m));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final s in segs) s.toJson()]),
        flush: true);
    await tmp.rename(f.path);
    m.firstLine = segs.isEmpty ? '' : segs.first.text;
    m.speakerCount = segs.map((s) => s.speaker).where((s) => s > 0).toSet().length;
    await save(m);
  }

  /// A new transcript from the engine: becomes the original and, with the
  /// user's word fixes in [working] when given, the working copy. An
  /// earlier original is kept beside it with a date.
  Future<void> saveNewTranscript(
    Meeting m,
    List<Segment> segs, {
    List<Segment>? working,
  }) async {
    final o = File(_oPath(m));
    if (await o.exists()) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await o.rename('${m.folder}/transcript.original.$stamp.json');
    }
    await o.writeAsString(jsonEncode([for (final s in segs) s.toJson()]),
        flush: true);
    await saveTranscript(m, working ?? segs);
  }

  Future<List<Segment>> restoreOriginal(Meeting m) async {
    final segs = await transcript(m, original: true);
    await saveTranscript(m, segs);
    return segs;
  }

  // ---- sizes and cleanup ----

  static int dirBytes(String path) {
    final d = Directory(path);
    if (!d.existsSync()) return 0;
    var n = 0;
    for (final e in d.listSync(recursive: true)) {
      if (e is File) n += e.lengthSync();
    }
    return n;
  }

  int audioBytes(Meeting m) => dirBytes('${m.folder}/audio');
  int totalBytes(Meeting m) => dirBytes(m.folder);

  /// Deletes only the audio of [m]; the transcript stays.
  Future<void> deleteAudio(Meeting m) async {
    final d = Directory('${m.folder}/audio');
    if (await d.exists()) await d.delete(recursive: true);
    await Directory('${m.folder}/audio').create();
  }

  Future<void> moveToTrash(Meeting m) async {
    final name = Directory(m.folder).uri.pathSegments
        .where((s) => s.isNotEmpty)
        .last;
    var target = '$trashDir/$name';
    if (await Directory(target).exists()) target = '${target}_${m.id}';
    await File('${m.folder}/.trashed').writeAsString(
      DateTime.now().toIso8601String(),
    );
    await Directory(m.folder).rename(target);
    m.folder = target;
  }

  Future<void> restore(Meeting m) async {
    final name = Directory(m.folder).uri.pathSegments
        .where((s) => s.isNotEmpty)
        .last;
    var target = '$meetingsDir/$name';
    if (await Directory(target).exists()) target = '${target}_${m.id}';
    final mark = File('${m.folder}/.trashed');
    if (await mark.exists()) await mark.delete();
    await Directory(m.folder).rename(target);
    m.folder = target;
  }

  DateTime trashedAt(Meeting m) {
    final f = File('${m.folder}/.trashed');
    try {
      return DateTime.parse(f.readAsStringSync());
    } catch (_) {
      return DateTime.now();
    }
  }

  /// Removes a meeting that was just created and holds no recording yet.
  Future<void> deleteMeetingFolder(Meeting m) async {
    if (!m.folder.startsWith('$meetingsDir/')) return;
    if (audioParts(m).isNotEmpty) return;
    await Directory(m.folder).delete(recursive: true);
  }

  Future<void> deleteForever(Meeting m) async {
    // Only ever deletes inside the trash folder.
    if (!m.folder.startsWith('$trashDir/')) return;
    await Directory(m.folder).delete(recursive: true);
  }

  /// Removes trash older than [trashDays] days. Returns how many.
  Future<int> purgeOldTrash() async {
    var n = 0;
    final limit = DateTime.now().subtract(const Duration(days: trashDays));
    for (final m in await list(trash: true)) {
      if (trashedAt(m).isBefore(limit)) {
        await deleteForever(m);
        n++;
      }
    }
    return n;
  }
}
