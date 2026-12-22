/// Saved people who may appear in meetings, with their voice prints.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'voice_engine.dart';
import '../platform.dart';
import 'safe_file.dart';

/// One voice sample of a person: recorded in the app or taken from a
/// meeting where the user confirmed who spoke.
class VoicePrint {
  VoicePrint({
    required this.embedding,
    required this.source,
    required this.createdAt,
    this.note = '',
    this.file,
    this.model = voiceModelId,
  });

  final List<double> embedding;

  /// sample (recorded in the app) or meeting.
  final String source;
  final DateTime createdAt;

  /// Meeting title, for prints taken from a meeting.
  final String note;

  /// Recorded WAV inside the people folder, for samples.
  final String? file;

  /// Model that made the embedding; prints of another model are not compared.
  final String model;

  Map<String, dynamic> toJson() => {
    'e': embedding,
    'source': source,
    'at': createdAt.toIso8601String(),
    if (note.isNotEmpty) 'note': note,
    if (file != null) 'file': file,
    'model': model,
  };

  factory VoicePrint.fromJson(Map<String, dynamic> j) => VoicePrint(
    embedding: [for (final x in (j['e'] as List? ?? [])) (x as num).toDouble()],
    source: '${j['source'] ?? 'sample'}',
    createdAt: DateTime.tryParse('${j['at']}') ?? DateTime(2026),
    note: '${j['note'] ?? ''}',
    file: j['file'] as String?,
    model: '${j['model'] ?? voiceModelId}',
  );
}

class Person {
  Person({
    required this.id,
    required this.name,
    this.note = '',
    List<VoicePrint>? prints,
  }) : prints = prints ?? [];

  final String id;
  String name;

  /// Role, company or anything that helps tell people apart.
  String note;
  List<VoicePrint> prints;

  /// Prints usable with the current model.
  List<List<double>> get embeddings => [
    for (final p in prints)
      if (p.model == voiceModelId && p.embedding.isNotEmpty) p.embedding,
  ];

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (note.isNotEmpty) 'note': note,
    'prints': prints.map((p) => p.toJson()).toList(),
  };

  factory Person.fromJson(Map<String, dynamic> j) => Person(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    note: '${j['note'] ?? ''}',
    prints: [
      for (final p in (j['prints'] as List? ?? const []))
        if (p is Map) VoicePrint.fromJson(Map<String, dynamic>.from(p)),
    ],
  );
}

/// Keeps people in people/people.json next to their recorded samples.
class PeopleStore extends ChangeNotifier {
  PeopleStore._();
  static final PeopleStore instance = PeopleStore._();

  /// At most this many prints per person; the oldest meeting prints go first.
  static const maxPrints = 12;

  List<Person> people = [];
  bool _loaded = false;

  /// The file is there but could not be opened, so [people] is not what it
  /// holds: it is read again next time, and never saved over.
  bool _unread = false;
  Directory? _dir;

  Future<Directory> dir() async {
    if (_dir != null) return _dir!;
    final d = Directory('${(await appDocumentsDir()).path}/people');
    await d.create(recursive: true);
    return _dir = d;
  }

  Future<List<Person>> load() async {
    if (_loaded) return people;
    final f = File('${(await dir()).path}/people.json');
    if (await f.exists()) {
      try {
        people = [
          for (final p in jsonDecode(await readFileSafely(f)) as List)
            Person.fromJson(Map<String, dynamic>.from(p as Map)),
        ];
      } on FileSystemException catch (e) {
        debugPrint('people.json cannot be opened: $e');
        _unread = true;
        return people;
      } catch (e) {
        debugPrint('people.json unreadable: $e');
        await keepDamagedCopy(f);
      }
    }
    _loaded = true;
    _unread = false;
    return people;
  }

  /// Reads people.json again on next use, e.g. after a Drive sync replaced it.
  Future<void> reload() async {
    _loaded = false;
    await load();
    notifyListeners();
  }

  Future<void> _save() async {
    if (_unread) throw const FileSystemException('not read yet', 'people.json');
    final d = await dir();
    await writeFileSafely(
      File('${d.path}/people.json'),
      jsonEncode(people.map((p) => p.toJson()).toList()),
    );
    notifyListeners();
  }

  Person? byId(String id) => people.where((p) => p.id == id).firstOrNull;

  Person? byName(String name) {
    final q = name.trim().toLowerCase();
    return people.where((p) => p.name.trim().toLowerCase() == q).firstOrNull;
  }

  Future<Person> add(String name, {String note = ''}) async {
    await load();
    final p = Person(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.trim(),
      note: note.trim(),
    );
    people.add(p);
    people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _save();
    return p;
  }

  /// Finds a person by name or adds them.
  Future<Person> findOrAdd(String name) async {
    await load();
    return byName(name) ?? await add(name);
  }

  Future<void> update(Person p) async {
    people.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _save();
  }

  Future<void> addPrint(Person p, VoicePrint v) async {
    p.prints.add(v);
    while (p.prints.length > maxPrints) {
      final i = p.prints.indexWhere((x) => x.source == 'meeting');
      await _deleteFile(p.prints.removeAt(i < 0 ? 0 : i));
    }
    await _save();
  }

  Future<void> removePrint(Person p, VoicePrint v) async {
    p.prints.remove(v);
    await _deleteFile(v);
    await _save();
  }

  Future<void> remove(Person p) async {
    for (final v in p.prints) {
      await _deleteFile(v);
    }
    people.remove(p);
    await _save();
  }

  /// A new file path for a recorded sample.
  Future<String> newSamplePath() async =>
      '${(await dir()).path}/sample_${DateTime.now().millisecondsSinceEpoch}.wav';

  Future<void> _deleteFile(VoicePrint v) async {
    if (v.file == null) return;
    final f = File(v.file!);
    if (await f.exists()) await f.delete();
  }

  /// Voice prints by person id, for matching.
  Map<String, List<List<double>>> prints() => {
    for (final p in people)
      if (p.embeddings.isNotEmpty) p.id: p.embeddings,
  };
}
