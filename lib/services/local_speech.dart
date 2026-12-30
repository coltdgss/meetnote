/// On-device speech recognition: language packs (sherpa-onnx models) the
/// user downloads once, then live and after-meeting transcription that
/// runs on the phone or PC, offline and free. Nothing is sent anywhere.
///
/// Speech is cut into sentences by a voice activity detector (Silero VAD)
/// and each sentence is recognised by an offline model, in a background
/// isolate so the recording screen stays smooth.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:archive/archive_io.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../edition.dart';
import '../languages.dart';
import '../models.dart';
import 'app_log.dart';
import 'cohere_nano.dart';
import 'fetch_file.dart';
import 'lang_guard.dart';
import 'line_breaks.dart';
import 'live_stt.dart';
import 'stt.dart';
import 'vietnamese.dart';
import 'voice_engine.dart';
import 'wav_writer.dart';

/// Kind of model in a pack: decides how the recogniser is set up.
enum LocalModelKind {
  transducer,
  senseVoice,
  whisper,

  /// NVIDIA Parakeet TDT: a transducer exported from NeMo.
  nemoTransducer,

  /// NVIDIA Parakeet CTC, the Japanese one.
  nemoCtc,

  /// Dolphin CTC (40 Asian languages, detects the language itself).
  dolphin,

  /// Meta Omnilingual ASR CTC (1,600 languages, detects it itself).
  omnilingual,

  /// Cohere Transcribe 2.0 Nano: hears which language it is, also when it
  /// changes within a sentence. Not run by sherpa-onnx (cohere_nano.dart).
  cohereNano,
}

/// Where a pack's speakers are, so people see at a glance which pack is
/// theirs. Shown as sections, in this order.
enum PackGroup { vietnam, asia, europe, world }

/// One downloadable language pack.
class LocalPack {
  const LocalPack({
    required this.id,
    required this.name,
    required this.kind,
    required this.group,
    required this.languages,
    required this.downloadBytes,
    required this.diskMb,
    required this.files,
    this.moreLanguages = 0,
    this.heavy = false,
    this.minRamMb = 0,
    this.demanding = false,
  });

  /// Folder name, and the archive name in sherpa-onnx's asr-models release.
  final String id;

  /// Name shown in the pack list.
  final String name;
  final LocalModelKind kind;
  final PackGroup group;

  /// Meeting languages (codes, `auto` for any language) this pack
  /// transcribes. A pack with several languages also takes a mix of them.
  final List<String> languages;

  /// Languages it knows besides the app's meeting languages, shown as
  /// "+ N more" (people choose those with auto-detect).
  final int moreLanguages;

  /// Large or slow: never the first suggestion when a light pack covers
  /// the same languages.
  final bool heavy;

  /// Memory a device needs to run it comfortably. With less, a lighter
  /// pack is suggested; once installed it is used all the same.
  final int minRamMb;

  /// Offered only where it fits: on Windows and on phones with the memory
  /// for it (see [LocalPacks.strongPhone]).
  final bool demanding;
  final int downloadBytes;

  /// Space it takes once installed.
  final int diskMb;

  /// Role (encoder, decoder, joiner, model, tokens) -> file in the folder.
  /// Every other file of the archive is deleted after unpacking.
  final Map<String, String> files;

  String get url => '$_release/$id.tar.bz2';

  /// Whether it transcribes meeting language [lang] (a mix: all its parts).
  bool covers(String lang) {
    final mix = mixParts(lang);
    return mix.isEmpty
        ? languages.contains(lang)
        : languages.length > 1 && mix.every(languages.contains);
  }
}

const _release =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models';

/// Silero VAD, shared by every pack (about 0.6 MB).
const _vadUrl = '$_release/silero_vad.onnx';
const _vadBytes = 643854;

const _all = [
  'vi', 'ja', 'en', 'ko', 'zh', 'de', 'es', 'pt', //
  'fr', 'it', 'ru', 'nl', 'pl', 'tr', 'uk', 'sv', //
  'th', 'id', 'ms', 'tl', 'hi', 'bn', 'ar', 'fa', 'he',
];

/// Memory (as the system reports it) of a phone sold with 6 GB.
const bigPackRamMb = 5000;

/// Memory of a phone sold with 8 GB. Three models with the big Japanese one
/// took 2.2 GB at their peak (24/12/2026), against 1.2 GB with SenseVoice.
const hugePackRamMb = 7000;

/// Packs offered, best first: when several installed packs know a
/// language, the first one is used. The order follows errors measured on
/// 22/12/2026 (FLEURS, 40 sentences a language, clear / noisy, in %):
/// English Parakeet 5/12, SenseVoice 8/23, Whisper base 9/51; French 6/31
/// against 33/115 and Spanish 4/8 against 13/56 for Parakeet and Whisper
/// base; Vietnamese Zipformer 10/15, Dolphin 24/46; Japanese SenseVoice
/// 8/15, Dolphin 18/28, Parakeet for Japanese 5/9. Sizes checked 20/12/2026 (download =
/// archive, disk = the files kept). SenseVoice stays on the 2024-07-17
/// build: the 2025-09-09 one wrote Japanese test speech as kanji only.
const _everyPack = [
  // The user's own choice (heavy), so the best there is once installed.
  // Measured 24/12/2026 as above: Vietnamese 4/9, Japanese 3/5, English
  // 5/11. 0.1 s of work a second of speech on 4 cores, 1.2 GB of memory.
  LocalPack(
    id: 'sherpa-onnx-cohere-transcribe-2.0-nano-int8',
    name: 'Cohere Transcribe 2 Nano',
    kind: LocalModelKind.cohereNano,
    group: PackGroup.world,
    languages: nanoLanguages,
    moreLanguages: 1,
    heavy: true,
    demanding: true,
    minRamMb: hugePackRamMb,
    downloadBytes: 515904224,
    diskMb: 955,
    files: {
      'encoder': 'cohere-encoder.int8.onnx',
      'decoder': 'cohere-decoder.int8.onnx',
      'tokens': 'tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-zipformer-vi-int8-2025-04-20',
    name: 'Zipformer · Tiếng Việt',
    kind: LocalModelKind.transducer,
    group: PackGroup.vietnam,
    languages: ['vi'],
    downloadBytes: 60181038,
    diskMb: 78,
    files: {
      'encoder': 'encoder-epoch-12-avg-8.int8.onnx',
      'decoder': 'decoder-epoch-12-avg-8.onnx',
      'joiner': 'joiner-epoch-12-avg-8.int8.onnx',
      'tokens': 'tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8',
    name: 'Parakeet',
    kind: LocalModelKind.nemoTransducer,
    group: PackGroup.europe,
    languages: [
      'en',
      'de',
      'es',
      'pt',
      'fr',
      'it',
      'ru',
      'nl',
      'pl',
      'uk',
      'sv',
    ],
    moreLanguages: 14,
    minRamMb: bigPackRamMb,
    downloadBytes: 488251891,
    diskMb: 672,
    files: {
      'encoder': 'encoder.int8.onnx',
      'decoder': 'decoder.int8.onnx',
      'joiner': 'joiner.int8.onnx',
      'tokens': 'tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-nemo-parakeet-tdt_ctc-0.6b-ja-35000-int8',
    name: 'Parakeet · 日本語',
    kind: LocalModelKind.nemoCtc,
    group: PackGroup.asia,
    languages: ['ja'],
    minRamMb: hugePackRamMb,
    downloadBytes: 489389564,
    diskMb: 627,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
  LocalPack(
    id: 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17',
    name: 'SenseVoice · 日本語, English, 한국어, 中文',
    kind: LocalModelKind.senseVoice,
    group: PackGroup.asia,
    languages: ['ja', 'en', 'ko', 'zh'],
    moreLanguages: 1,
    downloadBytes: 163002883,
    diskMb: 229,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
  LocalPack(
    id: 'sherpa-onnx-dolphin-base-ctc-multi-lang-int8-2025-04-02',
    name: 'Dolphin',
    kind: LocalModelKind.dolphin,
    group: PackGroup.asia,
    languages: [
      'vi', 'ja', 'ko', 'zh', 'th', 'id', 'ms', 'tl', 'hi', 'bn', 'ar', //
      'fa', 'ru',
    ],
    moreLanguages: 27,
    downloadBytes: 80671385,
    diskMb: 105,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
  LocalPack(
    id: 'sherpa-onnx-whisper-turbo',
    name: 'Whisper turbo',
    kind: LocalModelKind.whisper,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 74,
    heavy: true,
    downloadBytes: 563790207,
    diskMb: 1037,
    files: {
      'encoder': 'turbo-encoder.int8.onnx',
      'decoder': 'turbo-decoder.int8.onnx',
      'tokens': 'turbo-tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-whisper-base',
    name: 'Whisper base',
    kind: LocalModelKind.whisper,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 74,
    downloadBytes: 207557382,
    diskMb: 161,
    files: {
      'encoder': 'base-encoder.int8.onnx',
      'decoder': 'base-decoder.int8.onnx',
      'tokens': 'base-tokens.txt',
    },
  ),
  LocalPack(
    id: 'sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12',
    name: 'Omnilingual',
    kind: LocalModelKind.omnilingual,
    group: PackGroup.world,
    languages: [..._all, 'auto'],
    moreLanguages: 1575,
    heavy: true,
    downloadBytes: 292571207,
    diskMb: 366,
    files: {'model': 'model.int8.onnx', 'tokens': 'tokens.txt'},
  ),
];

/// SenseVoice in the commercial edition (Owner, 26/12/2026). Its makers
/// state that paid and subscription apps may use it when they credit the
/// source and the authors and keep the model's name (read on 26/12/2026:
/// https://github.com/FunAudioLLM/SenseVoice/blob/main/MODEL_LICENSE.md);
/// model_credits.dart does. `--dart-define=MEETNOTE_SENSEVOICE=false`
/// leaves it out again.
const senseVoiceCleared = bool.fromEnvironment(
  'MEETNOTE_SENSEVOICE',
  defaultValue: true,
);

/// The Vietnamese Zipformer in the commercial edition (Owner, 26/12/2026).
/// The pack names its source, zzasdf/viet_iter3_pseudo_label, which is
/// under Apache 2.0 (read on 26/12/2026). Its author does not say where the
/// 70,000 hours of training speech come from: a lawyer looks at that before
/// sales open. `--dart-define=MEETNOTE_ZIPFORMER_VI=false` leaves it out
/// again, and Dolphin transcribes Vietnamese.
const zipformerViCleared = bool.fromEnvironment(
  'MEETNOTE_ZIPFORMER_VI',
  defaultValue: true,
);

/// The packs of this edition.
final List<LocalPack> localPacks = [
  for (final p in _everyPack)
    if (!isPlayEdition ||
        switch (p.kind) {
          LocalModelKind.senseVoice => senseVoiceCleared,
          LocalModelKind.transducer => zipformerViCleared,
          _ => true,
        })
      p,
];

/// The packs offered on this device, in the order of [localPacks].
List<LocalPack> get offeredPacks => [
  for (final p in localPacks)
    if (!p.demanding || LocalPacks.onWindows || LocalPacks.strongPhone) p,
];

/// Whether [p] only hears meetings again once they are over. On a phone a
/// model this big would drain the battery during the meeting, and running
/// out of memory then would cost the recording; afterwards it costs
/// nothing but the better transcript.
bool afterwardsOnly(LocalPack p) => p.demanding && !LocalPacks.onWindows;

/// Packs that transcribe meeting language [lang], best first. A mix takes
/// the packs that know all its languages, then those that detect any
/// language.
List<LocalPack> localPacksFor(String lang) {
  final exact = [
    for (final p in offeredPacks)
      if (p.covers(lang)) p,
  ];
  if (mixParts(lang).isEmpty) return exact;
  return [
    ...exact,
    for (final p in offeredPacks)
      if (!exact.contains(p) && p.covers('auto')) p,
  ];
}

/// The Vietnamese pack and SenseVoice, which together transcribe a mix of
/// Vietnamese and English, with or without Japanese, Korean or Chinese.
/// No light pack knows both well: Dolphin has no English, Whisper base
/// makes four times the mistakes in Vietnamese. Empty for other languages,
/// and on devices short of memory for two models.
List<LocalPack> pairFor(String lang) {
  final mix = mixParts(lang);
  final ram = LocalPacks.ramMb;
  LocalPack? of(LocalModelKind kind) =>
      localPacks.where((p) => p.kind == kind).firstOrNull;
  final vi = of(LocalModelKind.transducer);
  final others = of(LocalModelKind.senseVoice);
  if (vi == null ||
      others == null ||
      !mix.contains('vi') ||
      !mix.contains('en') ||
      !mix.every((l) => l == 'vi' || others.languages.contains(l)) ||
      (ram != null && ram < bigPackRamMb)) {
    return const [];
  }
  return [vi, others];
}

bool _hasPair(String lang, Set<String> installed) {
  final pair = pairFor(lang);
  return pair.isNotEmpty && pair.every((p) => installed.contains(p.id));
}

/// The pack for meeting language [lang]: the best one of [installed], or
/// else the one to suggest downloading.
LocalPack? localPackFor(String lang, [Set<String> installed = const {}]) {
  // What transcribes during the meeting: a pack for afterwards comes on top.
  final all = [
    for (final p in localPacksFor(lang))
      if (!afterwardsOnly(p)) p,
  ];
  final best = all.where((p) => installed.contains(p.id)).firstOrNull;
  if (best?.kind != LocalModelKind.cohereNano && _hasPair(lang, installed)) {
    return pairFor(lang).first;
  }
  if (best != null) return best;
  return _suggested(all);
}

/// The first of [packs] that suits this device, neither slow nor too big
/// for its memory.
LocalPack? _suggested(List<LocalPack> packs) {
  final ram = LocalPacks.ramMb;
  for (final p in packs) {
    if (!p.heavy && (ram == null || ram >= p.minRamMb)) return p;
  }
  return packs.firstOrNull;
}

/// Writing a sentence comes out in, which tells which specialist pack
/// should hear it.
enum SpokenScript { latin, eastAsian }

/// For a mix Dolphin transcribes: the packs that know one side of it much
/// better, by the writing of that side. Dolphin tells the languages apart
/// almost without fail, but makes about twice their mistakes, so it only
/// decides who hears each sentence. Best first for each side: with the
/// best one missing, the next one [installed] stands in. Empty for every
/// other meeting language, and on devices short of memory for three models.
Map<SpokenScript, LocalPack> expertPacksFor(
  String lang, [
  Set<String> installed = const {},
]) => {
  for (final e in _expertChoices(lang).entries)
    // An edition may leave out the packs for one side.
    if (e.value.isNotEmpty)
      e.key:
          e.value.where((p) => installed.contains(p.id)).firstOrNull ??
          e.value.first,
};

Map<SpokenScript, List<LocalPack>> _expertChoices(String lang) {
  final mix = mixParts(lang);
  final ram = LocalPacks.ramMb;
  // Whether Dolphin hears this mix does not depend on the big optional pack
  // being offered on this device.
  final first = localPacksFor(lang).where((p) => !p.demanding).firstOrNull;
  if (first?.kind != LocalModelKind.dolphin ||
      (ram != null && ram < bigPackRamMb)) {
    return const {};
  }
  LocalPack? of(LocalModelKind kind) =>
      localPacks.where((p) => p.kind == kind).firstOrNull;
  return {
    // Indonesian, Malay and Filipino use the same letters: with one of
    // them in the mix the writing does not give Vietnamese away.
    if (mix.contains('vi') && !mix.any(const {'id', 'ms', 'tl'}.contains))
      SpokenScript.latin: [?of(LocalModelKind.transducer)],
    if (mix.any(const {'ja', 'ko', 'zh'}.contains))
      SpokenScript.eastAsian: [
        // Knows Japanese only: Korean or Chinese next to it need SenseVoice.
        if (!mix.contains('ko') &&
            !mix.contains('zh') &&
            (ram == null || ram >= hugePackRamMb))
          ?of(LocalModelKind.nemoCtc),
        ?of(LocalModelKind.senseVoice),
      ],
  };
}

/// Packs that would make meeting language [lang] more accurate than those
/// [installed], when it can already be transcribed: the specialists of a
/// mix, or the best pack where a weaker one stands in. A heavy pack was
/// the user's own choice and is left at that.
List<LocalPack> betterPacksFor(String lang, Set<String> installed) {
  final now = localPackFor(lang, installed);
  if (now == null || !installed.contains(now.id) || now.heavy) return const [];
  if (pairFor(lang) case final pair when pair.isNotEmpty) {
    return [
      for (final p in pair)
        if (!installed.contains(p.id)) p,
    ];
  }
  if (now.kind == LocalModelKind.dolphin && mixParts(lang).isNotEmpty) {
    return [
      for (final p in expertPacksFor(lang).values)
        if (!installed.contains(p.id)) p,
    ];
  }
  final best = _suggested(localPacksFor(lang));
  return [
    if (best != null && best != now && !installed.contains(best.id)) best,
  ];
}

/// The writing most letters of [text] are in, or null for other scripts
/// and text without letters.
SpokenScript? scriptOf(String text) {
  int count(RegExp r) => r.allMatches(text).length;
  final latin = count(_latinLetter);
  // A Chinese character or kana stands for more speech than one letter.
  final east = count(_eastLetter) * 2;
  final all = count(_anyLetter);
  if (all == 0 || latin + east < all) return null;
  return east > latin ? SpokenScript.eastAsian : SpokenScript.latin;
}

final _anyLetter = RegExp(r'\p{L}', unicode: true);
final _latinLetter = RegExp(r'\p{Script=Latin}', unicode: true);
final _eastLetter = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);

/// Files and settings a recogniser needs; plain data, so it can be sent to
/// a background isolate.
class LocalModel {
  const LocalModel({
    required this.kind,
    required this.files,
    required this.language,
    required this.vad,
    this.experts = const {},
    this.other,
    this.terms = const [],
  });
  final LocalModelKind kind;

  /// Role -> absolute path.
  final Map<String, String> files;

  /// Meeting language code (`auto` lets the model detect it).
  final String language;
  final String vad;

  /// Models that hear a sentence again when it comes out in their writing
  /// (see [expertPacksFor]).
  final Map<SpokenScript, LocalModel> experts;

  /// For the Vietnamese pack in a mix: hears every sentence that is not
  /// Vietnamese (see [pairFor]).
  final LocalModel? other;

  /// Names and terms to listen for. Only the Vietnamese pack can.
  final List<String> terms;

  LocalModel withTerms(List<String> terms) => LocalModel(
    kind: kind,
    files: files,
    language: language,
    vad: vad,
    experts: {for (final e in experts.entries) e.key: e.value.withTerms(terms)},
    other: other?.withTerms(terms),
    terms: terms,
  );
}

/// Downloads, lists and deletes language packs.
class LocalPacks extends ChangeNotifier {
  LocalPacks._();
  static final LocalPacks instance = LocalPacks._();

  /// Folder for packs (tests point it elsewhere).
  @visibleForTesting
  static Future<Directory> Function() rootDir = () async =>
      Directory('${(await getApplicationSupportDirectory()).path}/asr');

  /// Memory of this device in MB, or null when the system does not say.
  /// Tests set it.
  static int? ramMb = _readRamMb();

  static int? _readRamMb() {
    try {
      if (Platform.isWindows) return _windowsRamMb();
      final m = RegExp(r'MemTotal:\s+(\d+) kB')
          .firstMatch(File('/proc/meminfo').readAsStringSync());
      return m == null ? null : int.parse(m[1]!) ~/ 1024;
    } catch (_) {
      return null;
    }
  }

  /// MEMORYSTATUSEX: its size, the load, then all memory in bytes.
  static int? _windowsRamMb() => using((a) {
    final status = a<Uint64>(8)
      ..asTypedList(8).fillRange(0, 8, 0)
      ..value = 64;
    final ok = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Uint64>),
          int Function(Pointer<Uint64>)
        >('GlobalMemoryStatusEx')(status);
    return ok == 0 ? null : status[1] ~/ (1024 * 1024);
  });

  /// Whether this is a Windows PC. Tests set it.
  static bool onWindows = Platform.isWindows;

  /// Whether this is a 64-bit Android phone sold with 8 GB of memory or
  /// more. Tests set it.
  static bool strongPhone =
      Abi.current() == Abi.androidArm64 && (ramMb ?? 0) >= hugePackRamMb;

  /// Pack id -> 0-1 while it downloads (1 while it unpacks).
  final Map<String, double> downloading = {};

  /// Pack id -> last download error.
  final Map<String, String> errors = {};

  /// Pack id -> bytes kept from a download that broke off.
  final Map<String, int> partial = {};

  /// Packs whose download lost its connection and is trying again.
  final Set<String> reconnecting = {};
  final Set<String> _cancel = {};
  Set<String> _installed = {};

  /// Ids of installed packs, as of the last [refresh].
  Set<String> get installed => _installed;

  Future<Directory> _root() async {
    final d = await rootDir();
    await d.create(recursive: true);
    return d;
  }

  Future<File> _vadFile() async =>
      File('${(await _root()).path}/silero_vad.onnx');

  Future<bool> _ready(LocalPack p) async {
    final dir = '${(await _root()).path}/${p.id}';
    if (!await File('$dir/.ready').exists()) return false;
    final vad = await _vadFile();
    return await vad.exists() && await vad.length() == _vadBytes;
  }

  /// Reads which packs are installed.
  Future<Set<String>> refresh() async {
    _installed = {
      for (final p in offeredPacks)
        if (await _ready(p)) p.id,
    };
    await _readPartial();
    notifyListeners();
    return _installed;
  }

  /// The best installed pack for meeting language [lang], if any.
  /// During the meeting ([live]) one for afterwards only when there is no
  /// other.
  Future<LocalPack?> _packFor(String lang, {bool live = false}) async {
    LocalPack? later;
    for (final p in localPacksFor(lang)) {
      if (!await _ready(p)) continue;
      if (!live || !afterwardsOnly(p)) return p;
      later ??= p;
    }
    return later;
  }

  /// The model that hears a meeting in [lang] again once it is over, better
  /// than what transcribed it live. Null when there is none, or when it is
  /// used live already.
  Future<LocalModel?> modelForAfterwards(String lang) async {
    final p = await _packFor(lang);
    if (p == null || !afterwardsOnly(p)) return null;
    final live = await _packFor(lang, live: true);
    if (live == p && !await _pairReady(lang)) return null;
    return _model(p, lang);
  }

  /// Whether meeting language [lang] can be transcribed on this device.
  Future<bool> readyFor(String lang) async =>
      await _packFor(lang) != null || await _pairReady(lang);

  Future<bool> _pairReady(String lang) async {
    final pair = pairFor(lang);
    for (final p in pair) {
      if (!await _ready(p)) return false;
    }
    return pair.isNotEmpty;
  }

  /// Recogniser files for meeting language [lang], or null when no pack
  /// for it is installed; [live] for use during the meeting.
  Future<LocalModel?> modelFor(String lang, {bool live = false}) async {
    var p = await _packFor(lang, live: live);
    if (live && p != null && afterwardsOnly(p) && await _pairReady(lang)) {
      p = null;
    }
    if (p?.kind != LocalModelKind.cohereNano && await _pairReady(lang)) {
      final [vi, others] = pairFor(lang);
      return _model(
        vi,
        lang,
        other: await _model(
          others,
          mixParts(lang).where(others.languages.contains).join('+'),
        ),
      );
    }
    if (p == null) return null;
    final mix = mixParts(lang);
    final ready = {
      for (final x in localPacks)
        if (await _ready(x)) x.id,
    };
    return _model(
      p,
      lang,
      experts: {
        if (p.kind == LocalModelKind.dolphin)
          for (final e in expertPacksFor(lang, ready).entries)
            if (ready.contains(e.value.id))
              e.key: await _model(
                e.value,
                // Only the languages of the mix this pack knows; it is told
                // which one when there is just one.
                mix.where(e.value.languages.contains).join('+'),
              ),
      },
    );
  }

  Future<LocalModel> _model(
    LocalPack p,
    String lang, {
    Map<SpokenScript, LocalModel> experts = const {},
    LocalModel? other,
  }) async {
    final dir = '${(await _root()).path}/${p.id}';
    final pieces = p.kind == LocalModelKind.transducer
        ? await _wordPieces(dir)
        : null;
    return LocalModel(
      kind: p.kind,
      files: {
        for (final e in p.files.entries) e.key: '$dir/${e.value}',
        'pieces': ?pieces,
      },
      language: lang,
      vad: (await _vadFile()).path,
      experts: experts,
      other: other,
    );
  }

  /// How the Vietnamese pack cuts words into pieces, needed to listen for
  /// terms. It comes with the app, because packs were always installed
  /// without it. Null when it cannot be written: terms are then left out.
  Future<String?> _wordPieces(String dir) async {
    final f = File('$dir/pieces.vocab');
    try {
      if (!await f.exists()) {
        final tmp = File('${f.path}.part');
        await tmp.writeAsString(
          await rootBundle.loadString('assets/asr/zipformer_vi_bpe.vocab'),
          flush: true,
        );
        await tmp.rename(f.path);
      }
      return f.path;
    } catch (e) {
      debugPrint('word pieces not written: $e');
      return null;
    }
  }

  /// Stops a download in progress.
  void cancel(String id) => _cancel.add(id);

  /// Waits until the download of pack [id] in progress ends, installed or
  /// not; returns at once when it is not downloading.
  Future<void> downloaded(String id) async {
    if (!downloading.containsKey(id)) return;
    final done = Completer<void>();
    void check() {
      if (!downloading.containsKey(id) && !done.isCompleted) done.complete();
    }

    addListener(check);
    try {
      await done.future;
    } finally {
      removeListener(check);
    }
  }

  /// Downloads and unpacks [p] (and the shared VAD), in the background of
  /// the app: progress is in [downloading], failures in [errors].
  Future<void> download(LocalPack p) async {
    if (downloading.containsKey(p.id)) return;
    downloading[p.id] = 0;
    errors.remove(p.id);
    _cancel.remove(p.id);
    notifyListeners();
    final root = await _root();
    final archive = File('${root.path}/${p.id}.tar.bz2');
    final dir = Directory('${root.path}/${p.id}');
    try {
      final vad = await _vadFile();
      if (!await vad.exists() || await vad.length() != _vadBytes) {
        await _fetch(_vadUrl, vad, _vadBytes, p.id, (_) {});
      }
      await _fetch(p.url, archive, p.downloadBytes, p.id, (f) {
        downloading[p.id] = f * .97;
        notifyListeners();
      });
      if (await dir.exists()) await dir.delete(recursive: true);
      final from = archive.path, to = root.path;
      // Unpacked as a stream in the background: never all in memory.
      await _runExtract(from, to);
      await _keepOnly(dir, p.files.values.toSet());
      for (final f in p.files.values) {
        if (!await File('${dir.path}/$f').exists()) {
          throw FileSystemException('missing after unpack', f);
        }
      }
      await File('${dir.path}/.ready').writeAsString(p.id);
      _installed = {..._installed, p.id};
      // What tells the speakers apart comes along (28 MB). Without it the
      // pack works all the same.
      if (speakersApartAllowed && !await VoiceEngine.instance.modelPresent()) {
        unawaited(
          VoiceEngine.instance.download().catchError(
            (Object e) => debugPrint('voice model not downloaded: $e'),
          ),
        );
      }
    } catch (e) {
      if (!_cancel.contains(p.id)) {
        errors[p.id] = redactSecrets('$e');
        debugPrint('pack ${p.id} not downloaded: $e');
      }
      if (await dir.exists()) await dir.delete(recursive: true);
    } finally {
      if (await archive.exists()) await archive.delete();
      _cancel.remove(p.id);
      downloading.remove(p.id);
      reconnecting.remove(p.id);
      await _readPartial();
      notifyListeners();
    }
  }

  Future<void> _fetch(
    String url,
    File out,
    int bytes,
    String id,
    void Function(double) progress,
  ) => fetchFile(
    url,
    out,
    bytes,
    cancelled: () => _cancel.contains(id),
    progress: progress,
    waiting: (w) {
      if (w ? reconnecting.add(id) : reconnecting.remove(id)) notifyListeners();
    },
  );

  /// Reads how much of each pack is waiting to be continued, and removes
  /// what was left behind more than a week ago: up to 500 MB each.
  Future<void> _readPartial() async {
    final root = await _root();
    final old = DateTime.now().subtract(const Duration(days: 7));
    final found = <String, int>{};
    for (final p in offeredPacks) {
      if (downloading.containsKey(p.id)) continue;
      final f = File('${root.path}/${p.id}.tar.bz2.part');
      try {
        if (!await f.exists()) continue;
        if (_installed.contains(p.id) ||
            (await f.lastModified()).isBefore(old)) {
          await f.delete();
        } else if (await f.length() case final n when n > 0) {
          found[p.id] = n;
        }
      } catch (e) {
        debugPrint('unfinished pack ${p.id}: $e');
      }
    }
    partial
      ..clear()
      ..addAll(found);
  }

  /// Deletes everything in [dir] but [keep] (test sounds, full-precision
  /// copies of the model, readmes).
  static Future<void> _keepOnly(Directory dir, Set<String> keep) async {
    await for (final e in dir.list()) {
      final name = e.path.split(Platform.pathSeparator).last.split('/').last;
      if (!keep.contains(name)) await e.delete(recursive: true);
    }
  }

  /// Removes an installed pack.
  Future<void> delete(LocalPack p) async {
    final dir = Directory('${(await _root()).path}/${p.id}');
    if (await dir.exists()) await dir.delete(recursive: true);
    _installed = {..._installed}..remove(p.id);
    notifyListeners();
  }
}

/// [terms] as the Vietnamese pack takes them: in capitals, without those
/// holding a character it has no [tokens] for (the engine refuses these).
@visibleForTesting
List<String> termsToHear(List<String> terms, Set<String> tokens) => [
  for (final t in terms)
    if (t.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ') case final up
        when up.isNotEmpty &&
            up.runes.every(
              (c) => c == 0x20 || tokens.contains(String.fromCharCode(c)),
            ))
      up,
];

/// How strongly terms are preferred. Measured 22/12/2026 on 60 sentences:
/// at 2 the names right went from 14 to 31 of 118 with fewer errors
/// overall; at 4 other words started to suffer.
const _termScore = 2.0;

/// Recogniser for [m]. Call [sherpa.initBindings] first.
sherpa.OfflineRecognizer _recognizer(LocalModel m) {
  final f = m.files;
  final pieces = f['pieces'];
  if (m.kind == LocalModelKind.transducer &&
      pieces != null &&
      m.terms.isNotEmpty) {
    Directory? tmp;
    try {
      final tokens = {
        for (final l in File(f['tokens']!).readAsLinesSync())
          l.split(' ').first,
      };
      final terms = termsToHear(m.terms, tokens);
      if (terms.isNotEmpty) {
        tmp = Directory.systemTemp.createTempSync('terms');
        final file = File('${tmp.path}/terms.txt')
          ..writeAsStringSync('${terms.join('\n')}\n');
        return sherpa.OfflineRecognizer(
          sherpa.OfflineRecognizerConfig(
            model: sherpa.OfflineModelConfig(
              transducer: sherpa.OfflineTransducerModelConfig(
                encoder: f['encoder']!,
                decoder: f['decoder']!,
                joiner: f['joiner']!,
              ),
              tokens: f['tokens']!,
              modelingUnit: 'bpe',
              bpeVocab: pieces,
              numThreads: 2,
              debug: false,
            ),
            decodingMethod: 'modified_beam_search',
            hotwordsFile: file.path,
            hotwordsScore: _termScore,
          ),
        );
      }
    } catch (e) {
      debugPrint('terms left out: $e');
    } finally {
      try {
        tmp?.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
  // Auto and mixes: the model detects the language of each piece.
  final lang = languageOf(m.language) == null ? '' : m.language;
  final model = switch (m.kind) {
    LocalModelKind.transducer => sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        joiner: f['joiner']!,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.senseVoice => sherpa.OfflineModelConfig(
      senseVoice: sherpa.OfflineSenseVoiceModelConfig(
        model: f['model']!,
        language: lang,
        useInverseTextNormalization: true,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.nemoTransducer => sherpa.OfflineModelConfig(
      transducer: sherpa.OfflineTransducerModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        joiner: f['joiner']!,
      ),
      tokens: f['tokens']!,
      modelType: 'nemo_transducer',
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.nemoCtc => sherpa.OfflineModelConfig(
      nemoCtc: sherpa.OfflineNemoEncDecCtcModelConfig(model: f['model']!),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.dolphin => sherpa.OfflineModelConfig(
      dolphin: sherpa.OfflineDolphinModelConfig(model: f['model']!),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.omnilingual => sherpa.OfflineModelConfig(
      omnilingual: sherpa.OfflineOmnilingualAsrCtcModelConfig(
        model: f['model']!,
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.whisper => sherpa.OfflineModelConfig(
      whisper: sherpa.OfflineWhisperModelConfig(
        encoder: f['encoder']!,
        decoder: f['decoder']!,
        language: lang,
        task: 'transcribe',
      ),
      tokens: f['tokens']!,
      numThreads: 2,
      debug: false,
    ),
    LocalModelKind.cohereNano => throw StateError('not a sherpa-onnx model'),
  };
  return sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(model: model));
}

sherpa.VoiceActivityDetector _vad(LocalModel m) => sherpa.VoiceActivityDetector(
  config: sherpa.VadModelConfig(
    sileroVad: sherpa.SileroVadModelConfig(
      model: m.vad,
      // Below the usual 0.5 so a voice far from the microphone still counts
      // as speech; live sound also arrives lifted (live_gain.dart).
      // Cohere's model writes nothing for noise, so it may hear fainter
      // sound still: a third more text in a quiet phone meeting.
      threshold: m.kind == LocalModelKind.cohereNano ? .2 : .4,
      minSilenceDuration: .5,
      minSpeechDuration: .25,
      // A sentence is cut at 15 s, so a line never waits long.
      maxSpeechDuration: 15,
    ),
    numThreads: 1,
    debug: false,
  ),
  bufferSizeInSeconds: 60,
);

/// A line of speech: start and end in seconds, the text, and how sure the
/// model is of it (0-1) when it says.
typedef HeardLine = (double start, double end, String text, double? sure);

/// What a recogniser wrote, and when it heard each piece of it (seconds
/// from the start of the sound); no times when the model gives none.
typedef Heard = ({String text, String lang, WordTimes? times});

/// When the letters of a sentence were spoken.
class WordTimes {
  WordTimes(List<String> tokens, List<double> at) {
    for (var i = 0; i < tokens.length && i < at.length; i++) {
      final n = _anySign.allMatches(tokens[i]).length;
      if (n == 0) continue;
      _from.add(letters);
      _at.add(at[i]);
      letters += n;
    }
    final gaps = [for (var i = 1; i < _at.length; i++) _at[i] - _at[i - 1]]
      ..sort();
    if (gaps.isNotEmpty) _usual = gaps[gaps.length ~/ 2];
  }

  /// Letters before each token that has any, and its time.
  final List<int> _from = [];
  final List<double> _at = [];
  double _usual = 0;
  int letters = 0;

  int _token(double share) {
    // Half a letter of slack: tidying the text may have changed a few.
    final n = share * letters - .5;
    final i = _from.indexWhere((f) => f >= n);
    return i < 0 ? _from.length - 1 : i;
  }

  bool get known => _at.length > 1;

  /// Time at which the word after [share] (0-1) of the letters begins.
  double at(double share) => _at[_token(share)];

  /// Seconds of silence before that word. The times are those of the
  /// beginnings, so what a token usually takes is left out twice.
  double pause(double share) {
    final i = _token(share);
    return i < 1 ? 0 : math.max(0, _at[i] - _at[i - 1] - 2 * _usual);
  }
}

final _anySign = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// One line of [text], spoken from [start] to [end], as the lines the
/// language [langs] allows is broken into (line_breaks.dart).
List<HeardLine> brokenLines(
  double start,
  double end,
  String text,
  double? sure,
  List<String> langs, [
  WordTimes? times,
]) {
  if (text.isEmpty) return const [];
  final before = [0];
  for (var i = 0; i < text.length; i++) {
    before.add(before.last + (_anySign.hasMatch(text[i]) ? 1 : 0));
  }
  final all = before.last;
  final known = times != null && times.known && all > 0;
  double share(int at) => all == 0 ? 0 : before[at] / all;
  final parts = breakLines(
    text,
    lineLanguage(text, langs),
    pause: known ? (at) => times.pause(share(at)) : null,
  );
  final out = <HeardLine>[];
  var from = start;
  for (final p in parts) {
    final last = p.end == text.length;
    final to = last
        ? end
        : (known
                  ? start + times.at(share(p.end))
                  : start + (end - start) * share(p.end))
              .clamp(from, end)
              .toDouble();
    out.add((from, to, text.substring(p.start, p.end).trim(), sure));
    from = to;
  }
  return out;
}

/// The recognisers of one transcription: the pack's own, and those of the
/// specialists of a mix, loaded when first needed.
class _Hearing {
  _Hearing(this.model) {
    if (model.kind == LocalModelKind.cohereNano) {
      final known = _langs.length == 1 ? _langs.single : null;
      _nano = CohereNano(
        encoder: model.files['encoder']!,
        decoder: model.files['decoder']!,
        tokens: model.files['tokens']!,
        language: known,
      );
    } else {
      _main = _recognizer(model);
    }
  }
  final LocalModel model;
  late final sherpa.OfflineRecognizer _main;
  CohereNano? _nano;
  final Map<SpokenScript, sherpa.OfflineRecognizer?> _experts = {};
  late final sherpa.OfflineRecognizer? _other = model.other == null
      ? null
      : _recognizer(model.other!);
  late final _langs = spokenParts(model.language);

  /// Lines of one stretch of speech: one, or two when the talk goes over to
  /// the other language in it.
  List<HeardLine> lines(Float32List samples) {
    final end = samples.length / liveSampleRate;
    if (end > _maxLineSec) {
      final cut = quietestMiddle(samples);
      final at = cut / liveSampleRate;
      return [
        ...lines(Float32List.sublistView(samples, 0, cut)),
        for (final (a, b, text, sure) in lines(
          Float32List.sublistView(samples, cut),
        ))
          (at + a, at + b, text, sure),
      ];
    }
    if (_nano != null) return _nanoLines(samples);
    final turn = _turn(samples);
    if (turn != null) {
      final at = turn / liveSampleRate;
      final a = text(Float32List.sublistView(samples, 0, turn));
      final b = text(Float32List.sublistView(samples, turn));
      if (a.text.isNotEmpty && b.text.isNotEmpty) {
        return [
          ...brokenLines(0, at, a.text, null, _langs, a.times),
          ...brokenLines(at, end, b.text, null, _langs, b.times),
        ];
      }
    }
    final all = text(samples);
    return brokenLines(0, end, all.text, null, _langs, all.times);
  }

  /// Work to do before anyone needs it, one model at a time: loads the
  /// specialists of a mix and lets each model work once, as the first time
  /// takes longer.
  List<void Function()> get warmUps {
    final hush = Float32List(liveSampleRate);
    void once(sherpa.OfflineRecognizer? rec) {
      if (rec != null) _decode(rec, hush);
    }

    if (_nano case final nano?) return [() => nano.hear(hush)];
    return [
      () => once(_main),
      for (final script in model.experts.keys) () => once(_expert(script)),
      if (model.other != null) () => once(_other),
    ];
  }

  /// Which specialist hears the sentence going on; null while that is open.
  SpokenScript? _draftScript;

  /// Text of [samples], a piece of a sentence still going on. Once a few
  /// seconds have told the language, only the model for it works; the whole
  /// sentence is heard again with [lines] when it ends.
  String draftText(Float32List samples) {
    if (_nano != null) return _nanoText(samples).text;
    final known = _draftScript;
    if (known != null) {
      final expert = _other != null
          ? (known == SpokenScript.latin ? _main : _other)
          : _expert(known);
      if (expert != null) {
        final h = _decode(expert, samples);
        final t = cleanLocalText(keepSpoken(h.text, _langs, heardAs: h.lang));
        if (t.isNotEmpty) return t;
      }
      _draftScript = null;
    }
    final sure = samples.length >= _tellLanguageSec * liveSampleRate;
    if (_other != null) {
      final r = _either(samples);
      // Here the "writing" stands for Vietnamese or not.
      if (sure && r.text.isNotEmpty) {
        _draftScript = r.vietnamese
            ? SpokenScript.latin
            : SpokenScript.eastAsian;
      }
      return r.text;
    }
    final t = text(samples).text;
    if (sure && model.experts.isNotEmpty) _draftScript = scriptOf(t);
    return t;
  }

  /// Another piece or sentence begins: anyone may speak in it.
  void newDraft() => _draftScript = null;

  /// [lines] with Cohere's model, which hears every language itself. Only a
  /// sentence that comes out in two writings is parted, where one speaker
  /// (an interpreter, mostly) takes over from the other.
  List<HeardLine> _nanoLines(Float32List samples) {
    final end = samples.length / liveSampleRate;
    final all = _nanoText(samples);
    if (all.text.isEmpty) return const [];
    if (samples.length >= 2 * minTurnSec * liveSampleRate &&
        inTwoScripts(all.text)) {
      final edges = [0, ...quietPoints(samples), samples.length];
      final turn = edges.length < 3
          ? null
          : languageTurn([
              for (var i = 0; i + 1 < edges.length; i++)
                (
                  edges[i],
                  scriptOf(
                    _nanoText(
                      Float32List.sublistView(samples, edges[i], edges[i + 1]),
                    ).text,
                  ),
                ),
            ], samples.length);
      if (turn != null) {
        final at = turn / liveSampleRate;
        final a = _nanoText(Float32List.sublistView(samples, 0, turn));
        final b = _nanoText(Float32List.sublistView(samples, turn));
        if (a.text.isNotEmpty && b.text.isNotEmpty) {
          return [
            ...brokenLines(0, at, a.text, a.sure, _langs),
            ...brokenLines(at, end, b.text, b.sure, _langs),
          ];
        }
      }
    }
    return brokenLines(0, end, all.text, all.sure, _langs);
  }

  ({String text, double sure}) _nanoText(Float32List samples) {
    final r = _nano!.hear(samples);
    if (madeUp(r.sure, samples.length / liveSampleRate)) {
      return (text: '', sure: 0);
    }
    return (
      text: cleanLocalText(keepSpoken(r.text, _langs), allCaps: false),
      sure: r.sure,
    );
  }

  /// The sample where one language gives way to the other, or null. An
  /// interpreter starts right after the speaker, without the pause that
  /// ends a sentence, and a specialist drops what is not in its language.
  int? _turn(Float32List samples) {
    if ((model.experts.length < 2 && model.other == null) ||
        samples.length < 2 * minTurnSec * liveSampleRate) {
      return null;
    }
    final cuts = quietPoints(samples);
    if (cuts.isEmpty) return null;
    final edges = [0, ...cuts, samples.length];
    SpokenScript? heard(int a, int b) {
      final piece = Float32List.sublistView(samples, a, b);
      if (_other != null) {
        // Here the "writing" stands for Vietnamese or not.
        final (:text, :vietnamese, times: _) = _either(piece);
        if (text.isEmpty) return null;
        return vietnamese ? SpokenScript.latin : SpokenScript.eastAsian;
      }
      return scriptOf(_decode(_main, piece).text);
    }

    return languageTurn([
      for (var i = 0; i + 1 < edges.length; i++)
        (edges[i], heard(edges[i], edges[i + 1])),
    ], samples.length);
  }

  /// Text of one sentence, only in the languages of the meeting.
  Heard text(Float32List samples) {
    Heard tidy(Heard h, String kept) =>
        (text: cleanLocalText(kept), lang: h.lang, times: h.times);
    if (_other != null) {
      final r = _either(samples);
      return (text: r.text, lang: '', times: r.times);
    }
    final first = _decode(_main, samples);
    final kept = keepSpoken(first.text, _langs, heardAs: first.lang);
    // A wrong guess stays out: a specialist would make up words for it.
    if (kept.isEmpty || model.experts.isEmpty) return tidy(first, kept);
    final expert = _expert(scriptOf(kept));
    if (expert == null) return tidy(first, kept);
    final again = _decode(expert, samples);
    final better = tidy(
      again,
      keepSpoken(again.text, _langs, heardAs: again.lang),
    );
    return better.text.isEmpty ? tidy(first, kept) : better;
  }

  /// What the Vietnamese pack wrote when it is Vietnamese, else what the
  /// other pack heard; the Vietnamese again when that is no language of
  /// the meeting.
  ({String text, bool vietnamese, WordTimes? times}) _either(
    Float32List samples,
  ) {
    final first = _decode(_main, samples);
    final vi = cleanLocalText(first.text);
    final sec = samples.length / liveSampleRate;
    if (soundsVietnamese(vi, sec)) {
      return (text: vi, vietnamese: true, times: first.times);
    }
    final r = _decode(_other!, samples);
    final rest = [
      for (final l in _langs)
        if (l != 'vi') l,
    ];
    final other = cleanLocalText(keepSpoken(r.text, rest, heardAs: r.lang));
    return other.isEmpty
        ? (text: vi, vietnamese: true, times: first.times)
        : (text: other, vietnamese: false, times: r.times);
  }

  sherpa.OfflineRecognizer? _expert(SpokenScript? script) {
    final m = model.experts[script];
    if (m == null) return null;
    return _experts.putIfAbsent(script!, () {
      try {
        return _recognizer(m);
      } catch (e) {
        debugPrint('specialist pack not loaded: $e');
        return null;
      }
    });
  }

  void free() {
    _nano?.free();
    if (_nano == null) _main.free();
    for (final r in _experts.values) {
      r?.free();
    }
    if (model.other != null) _other?.free();
  }
}

/// Longest stretch recognised at once. Someone who hardly pauses is not cut
/// by the VAD (74 s on a real meeting); that takes much memory and makes
/// one endless line.
const _maxLineSec = 30;

/// Seconds of speech from which the language heard in a draft is trusted.
const _tellLanguageSec = 2.5;

/// Shortest stretch of a language worth its own line. Below it the piece
/// is as likely laughter or a borrowed word: on a real 46-minute meeting
/// with an interpreter (24/12/2026) 5 s kept the 5 real changes and none
/// of the wrong ones.
const minTurnSec = 5;

/// The sample in the middle third of [x] around which it is quietest: the
/// best place to cut speech that never pauses.
@visibleForTesting
int quietestMiddle(Float32List x) {
  const frame = liveSampleRate ~/ 10;
  var best = x.length ~/ 2;
  var least = double.infinity;
  for (var a = x.length ~/ 3; a + frame <= x.length * 2 ~/ 3; a += frame ~/ 2) {
    final p = _power(x, a, a + frame);
    if (p < least) {
      least = p;
      best = a + frame ~/ 2;
    }
  }
  return best;
}

/// Samples in the middle of the short pauses of [x], at least 1.5 s apart.
@visibleForTesting
List<int> quietPoints(Float32List x) {
  const frame = liveSampleRate ~/ 50;
  final loud = [
    for (var i = 0; i + frame <= x.length; i += frame) _power(x, i, i + frame),
  ];
  if (loud.isEmpty) return const [];
  // 22 dB below the louder parts of this stretch.
  final speech = ([...loud]..sort())[(loud.length * .85).floor()];
  final quiet = speech / 158;
  final out = <int>[];
  var from = 0;
  for (var i = 0; i <= loud.length; i++) {
    if (i < loud.length && loud[i] < quiet) continue;
    final mid = (from + i) ~/ 2 * frame;
    if (i - from >= 8 &&
        mid - (out.lastOrNull ?? 0) >= liveSampleRate * 3 ~/ 2 &&
        x.length - mid >= liveSampleRate) {
      out.add(mid);
    }
    from = i + 1;
  }
  return out;
}

double _power(Float32List x, int a, int b) {
  var sum = 0.0;
  for (var i = a; i < b; i++) {
    sum += x[i] * x[i];
  }
  return sum / (b - a);
}

/// Where the language changes, once, between pieces (first sample, writing)
/// of a stretch of [length] samples; null when it does not, goes back and
/// forth, or either side is short. A piece without writing goes with the
/// one before it.
@visibleForTesting
int? languageTurn(List<(int, SpokenScript?)> pieces, int length) {
  SpokenScript? now;
  int? turn;
  for (final (at, script) in pieces) {
    if (script == null || script == now) continue;
    if (now != null) {
      if (turn != null) return null;
      turn = at;
    }
    now = script;
  }
  const min = minTurnSec * liveSampleRate;
  return turn != null && turn >= min && length - turn >= min ? turn : null;
}

Heard _decode(sherpa.OfflineRecognizer rec, Float32List samples) {
  final s = rec.createStream();
  try {
    s.acceptWaveform(samples: samples, sampleRate: liveSampleRate);
    rec.decode(s);
    final r = rec.getResult(s);
    return (
      text: r.text,
      lang: r.lang,
      times: r.timestamps.isEmpty ? null : WordTimes(r.tokens, r.timestamps),
    );
  } finally {
    s.free();
  }
}

/// Tidies a recogniser's text: no spaces at the ends or doubled, and no
/// lines that are only punctuation (models write those for noise).
/// Text in capitals only (the Vietnamese model writes that way) becomes
/// ordinary sentence case. Not with [allCaps] off, for models that write
/// capitals where they belong ("AI" in a Japanese sentence).
String cleanLocalText(String text, {bool allCaps = true}) {
  var t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t)) return '';
  if (allCaps && t.toUpperCase() == t && t.toLowerCase() != t) {
    t = t.toLowerCase();
    t = t[0].toUpperCase() + t.substring(1);
  }
  return t;
}

/// Whether a line Cohere's model is only [sure] (0-1) of is left out: for a
/// second or two of unclear sound it writes stock phrases, at times in a
/// language nobody speaks. Longer lines stay and are marked as unsure.
bool madeUp(double sure, double seconds) => sure < .5 && seconds < 4;

/// Whether [text] holds a fair share of both Latin and East Asian writing:
/// two languages, not a name or a borrowed word.
bool inTwoScripts(String text) {
  final latin = _latinLetter.allMatches(text).length;
  final east = _eastLetter.allMatches(text).length * 2;
  return latin > 0 && east > 0 && math.min(latin, east) * 5 >= latin + east;
}

/// Converts little-endian 16-bit PCM to samples in -1..1.
Float32List pcmToFloat(Uint8List pcm) {
  final d = ByteData.sublistView(pcm);
  final out = Float32List(pcm.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = d.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Lines of [samples], seconds counted from [offset].
List<HeardLine> transcribeSamples(
  LocalModel m,
  Float32List samples, {
  double offset = 0,
}) {
  sherpa.initBindings();
  final hearing = _Hearing(m);
  final vad = _vad(m);
  final out = <HeardLine>[];
  void drain() {
    while (!vad.isEmpty()) {
      final seg = vad.front();
      vad.pop();
      final at = offset + seg.start / liveSampleRate;
      for (final (a, b, text, sure) in hearing.lines(seg.samples)) {
        out.add((at + a, at + b, text, sure));
      }
    }
  }

  try {
    const w = 512;
    for (var i = 0; i + w <= samples.length; i += w) {
      vad.acceptWaveform(Float32List.sublistView(samples, i, i + w));
      drain();
    }
    vad.flush();
    drain();
  } finally {
    vad.free();
    hearing.free();
  }
  return out;
}

/// The device is too slow for a model (see [LocalStt.slowest]).
class TooSlow implements Exception {
  const TooSlow();
}

/// After-meeting transcription with an installed pack. Lines get one
/// speaker; the pipeline tells voices apart afterwards when it can.
class LocalStt implements SpeechToText {
  LocalStt(this.model, {this.slowest = double.infinity});
  final LocalModel model;

  /// Seconds of work a second of sound may take. When a long recording goes
  /// slower than this, [TooSlow] is thrown after the first piece.
  final double slowest;

  /// Seconds decoded and recognised at a time: bounded memory on long
  /// meetings, and one model load per piece.
  static const pieceSec = 600.0;

  @override
  Future<List<Segment>> transcribe(
    File audio, {
    required String language,
    List<String> keyterms = const [],
    void Function(String)? onProgress,
    String? resumeJob,
    void Function(String? job)? onJob,
    double durationSec = 0,
  }) async {
    final wav = audio.path.toLowerCase().endsWith('.wav');
    var total = durationSec;
    if (total <= 0 && wav) total = (await audio.length() - 44) / 32000;
    if (total <= 0) total = 6 * 3600; // unknown: read until nothing is left
    final m = model.withTerms(keyterms);
    final out = <Segment>[];
    for (var a = 0.0; a < total; a += pieceSec) {
      final clock = Stopwatch()..start();
      final b = a + pieceSec;
      final samples = wav
          ? await readWavRange(audio.path, a, b)
          : await VoiceEngine.instance.decodeRanges(audio.path, [(a, b)]);
      if (samples.isEmpty) break;
      final lines = await _runTranscribe(m, samples, a);
      out.addAll([
        for (final (s, e, t, sure) in lines)
          Segment(speaker: 'A', text: t, start: s, end: e, confidence: sure),
      ]);
      if (a == 0 &&
          b < total &&
          clock.elapsedMilliseconds / 1000 > pieceSec * slowest) {
        throw const TooSlow();
      }
    }
    return out;
  }
}

/// Live transcription on the device: audio goes to a background isolate
/// that cuts sentences with the VAD and recognises each one.
class LocalLive extends LiveConnection {
  LocalLive(
    this.language, {
    this.terms = const [],
    @visibleForTesting this.model,
  });

  /// Used instead of the installed pack.
  final LocalModel? model;
  final String language;
  final List<String> terms;

  Isolate? _iso;
  SendPort? _to;
  final _done = Completer<void>();
  Completer<void>? _ended;

  @override
  bool get canStall => false;

  @override
  bool get interimIsDraft => true;

  @override
  Future<void> open() async {
    final model =
        this.model ?? await LocalPacks.instance.modelFor(language, live: true);
    if (model == null) throw StateError('no_local_pack');
    final from = ReceivePort();
    final ready = Completer<SendPort>();
    from.listen((msg) {
      switch (msg) {
        case SendPort p:
          ready.complete(p);
        case (double a, double b, String text, double? sure):
          onFinal?.call([
            Segment(
              speaker: 'A',
              text: text,
              start: a,
              end: b,
              confidence: sure,
            ),
          ]);
        case LiveWork work:
          onWork?.call(work);
        case _Note(:final text):
          // Printed here: the log is kept by this isolate.
          debugPrint(text);
        case _SoFar(:final text):
          onInterim?.call(text);
        case 'ended':
          _ended?.complete();
          from.close();
          if (!_done.isCompleted) _done.complete();
        case String error:
          if (!ready.isCompleted) ready.completeError(StateError(error));
          if (_ended case final ended? when !ended.isCompleted) {
            cut = true;
            ended.complete();
          }
          from.close();
          if (!_done.isCompleted) _done.completeError(StateError(error));
      }
    });
    _iso = await Isolate.spawn(_liveWorker, (
      from.sendPort,
      model.withTerms(terms),
    ));
    _to = await ready.future;
  }

  @override
  void send(Uint8List pcm) => _to?.send((
    TransferableTypedData.fromList([pcm]),
    DateTime.now().microsecondsSinceEpoch,
  ));

  @override
  Future<void> end() async {
    final to = _to;
    if (to == null) return close();
    _ended = Completer<void>();
    to.send('end');
    // Recognising the last sentence takes a moment.
    await _ended!.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        cut = true;
        close();
      },
    );
  }

  @override
  void close() {
    _iso?.kill(priority: Isolate.immediate);
    _iso = null;
    _to = null;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

/// Words of a sentence that has not ended, from the background isolate.
class _SoFar {
  const _SoFar(this.text);
  final String text;
}

/// A line for the app's log, from the background isolate.
class _Note {
  const _Note(this.text);
  final String text;
}

/// Decides when a sentence still being spoken is worth recognising again,
/// so words show while someone talks on. What a look costs is measured, and
/// looks take two fifths of the time at most: a slow phone shows words less
/// often.
class DraftPace {
  /// Seconds of sound before the first words: half a second of it is from
  /// before the voice was noticed.
  static const first = .8;

  /// Seconds between two looks on a fast device.
  static const every = .4;

  /// Seconds the work may be behind the sound. Beyond it finished sentences
  /// go first, and drafts wait until it has caught up.
  static const maxLag = 1.0;

  double _cost = 0;
  double _last = 0;

  /// Whether to look again at a sentence now [seconds] long, with the work
  /// [lag] seconds behind.
  bool due(double seconds, {double lag = 0}) =>
      lag <= maxLag &&
      seconds >= first &&
      seconds - _last >= math.max(every, 1.5 * _cost);

  /// The look at [seconds] of speech took [cost] seconds.
  void took(double seconds, double cost) {
    _last = seconds;
    _cost = cost;
  }

  /// The sentence ended.
  void next() => _last = 0;
}

/// The words of a sentence that is still going on. Only its last seconds are
/// heard anew each time: what lies before a short pause is kept as it was
/// written, so a look costs as much late in a long sentence as early.
class DraftText {
  DraftText(this._hear, this._newPiece);

  final String Function(Float32List samples) _hear;
  final void Function() _newPiece;

  /// Seconds from which the older part is put aside, at a pause; and those
  /// from which it is even without one.
  static const _long = 5;
  static const _tooLong = 9;

  String _kept = '';
  int _keptTo = 0;

  /// Text of [all], the sentence so far.
  String look(Float32List all) {
    var rest = Float32List.sublistView(all, _keptTo);
    if (rest.length > _long * liveSampleRate) {
      final cut =
          quietPoints(rest).lastOrNull ??
          (rest.length > _tooLong * liveSampleRate
              ? quietestMiddle(rest)
              : null);
      if (cut != null) {
        _kept = _join(_kept, _hear(Float32List.sublistView(rest, 0, cut)));
        _keptTo += cut;
        _newPiece();
        rest = Float32List.sublistView(all, _keptTo);
      }
    }
    // Some models put spaces between Japanese or Chinese characters.
    return _join(_kept, _hear(rest)).replaceAll(_eastGap, '');
  }

  /// The sentence ended.
  void next() {
    _kept = '';
    _keptTo = 0;
    _newPiece();
  }

  static final _eastGap = RegExp(
    r'(?<=[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]) '
    r'(?=[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー])',
    unicode: true,
  );

  static String _join(String a, String b) {
    if (a.isEmpty || b.isEmpty) return a + b;
    if (_eastLetter.hasMatch(a[a.length - 1]) || _eastLetter.hasMatch(b[0])) {
      return '$a$b';
    }
    // Written as a sentence of its own, which it is not.
    final goesOn =
        b.substring(1) == b.substring(1).toLowerCase() &&
        !RegExp(r'[.!?…。！？]$').hasMatch(a);
    return '$a ${goesOn ? b[0].toLowerCase() + b.substring(1) : b}';
  }
}

/// How long the words of a meeting took to show, for the log that comes with
/// a bug report: numbers only, nothing of what was said.
class _LiveTimes {
  double warm = 0, lag = 0;
  final looks = <double>[], firsts = <double>[], finals = <double>[];

  @override
  String toString() {
    String of(List<double> x) {
      if (x.isEmpty) return '-';
      x.sort();
      String at(double q) => x[((x.length - 1) * q).round()].toStringAsFixed(2);
      return '${at(.5)}/${at(.9)}/${at(1)}';
    }

    return 'live timing (s, median/90%/most): models ready ${warm.toStringAsFixed(1)}, '
        'first words ${of(firsts)}, ${looks.length} drafts ${of(looks)}, '
        '${finals.length} sentences ${of(finals)}, most behind '
        '${lag.toStringAsFixed(1)}, ${Platform.numberOfProcessors} cores';
  }
}

void _liveWorker((SendPort, LocalModel) start) {
  final (out, model) = start;
  final _Hearing hearing;
  final sherpa.VoiceActivityDetector vad;
  try {
    sherpa.initBindings();
    hearing = _Hearing(model);
    vad = _vad(model);
  } catch (e) {
    out.send('$e');
    return;
  }
  final port = ReceivePort();
  out.send(port.sendPort);
  const w = 512;
  var buf = Float32List(0);
  var work = LiveWork.idle;

  // The sound since the last sentence, to show words before one ends.
  final open = <Float32List>[];
  var openFrom = 0; // sample at which [open] begins
  var fed = 0; // samples given to the voice detector
  final pace = DraftPace();
  final words = DraftText(hearing.draftText, hearing.newDraft);
  final times = _LiveTimes();
  var over = false;
  var lag = 0.0; // seconds the work is behind the sound
  var draft = '';

  void show(String text) {
    if (text == draft) return;
    draft = text;
    out.send(_SoFar(text));
  }

  /// Forgets the sound before sample [at].
  void forget(int at) {
    while (open.isNotEmpty && openFrom + open.first.length <= at) {
      openFrom += open.removeAt(0).length;
    }
  }

  /// Shows what was said so far while someone is still speaking.
  void soFar() {
    if (!vad.isDetected()) {
      // The detector notices a voice a moment after it began.
      forget(fed - liveSampleRate ~/ 2);
      pace.next();
      words.next();
      show('');
      return;
    }
    final seconds = (fed - openFrom) / liveSampleRate;
    if (!pace.due(seconds, lag: lag)) return;
    final all = Float32List(fed - openFrom);
    var n = 0;
    for (final x in open) {
      all.setAll(n, x);
      n += x.length;
    }
    final took = Stopwatch()..start();
    final text = words.look(all);
    final cost = took.elapsedMicroseconds / 1e6;
    pace.took(seconds, cost);
    times.looks.add(cost);
    if (draft.isEmpty && text.isNotEmpty) {
      times.firsts.add(seconds + lag + cost);
    }
    // Nothing made out this time says nothing against the words before.
    if (text.isNotEmpty) show(text);
  }

  void tell(LiveWork now) {
    if (now == work) return;
    work = now;
    out.send(now);
  }

  void drain() {
    while (!vad.isEmpty()) {
      // Said before the work: this isolate answers nothing meanwhile.
      tell(LiveWork.writing);
      final seg = vad.front();
      vad.pop();
      final at = seg.start / liveSampleRate;
      final took = Stopwatch()..start();
      for (final (a, b, text, sure) in hearing.lines(seg.samples)) {
        out.send((at + a, at + b, text, sure));
      }
      times.finals.add(took.elapsedMicroseconds / 1e6);
      words.next();
      show('');
      forget(seg.start + seg.samples.length);
      pace.next();
    }
    tell(vad.isDetected() ? LiveWork.listening : LiveWork.idle);
  }

  void take(Object? msg) {
    if (msg case (final TransferableTypedData sound, final int sentAt)) {
      lag = (DateTime.now().microsecondsSinceEpoch - sentAt) / 1e6;
      times.lag = math.max(times.lag, lag);
      final x = pcmToFloat(sound.materialize().asUint8List());
      final all = Float32List(buf.length + x.length)
        ..setAll(0, buf)
        ..setAll(buf.length, x);
      var i = 0;
      for (; i + w <= all.length; i += w) {
        vad.acceptWaveform(Float32List.sublistView(all, i, i + w));
      }
      open.add(Float32List.fromList(Float32List.sublistView(all, 0, i)));
      fed += i;
      buf = Float32List.fromList(Float32List.sublistView(all, i));
      drain();
      soFar();
    } else if (msg == 'end') {
      vad.flush();
      drain();
      over = true;
      vad.free();
      hearing.free();
      port.close();
      out.send(_Note('$times'));
      out.send('ended');
    }
  }

  port.listen((msg) {
    try {
      take(msg);
    } catch (e) {
      // Told, so a new session starts rather than waiting for words that
      // never come.
      port.close();
      out.send('$e');
    }
  });

  // Recording goes on meanwhile, and between two models the sound that
  // waited is worked off.
  final warm = hearing.warmUps;
  void next() {
    if (warm.isEmpty || over) return;
    final took = Stopwatch()..start();
    try {
      warm.removeAt(0)();
    } catch (e) {
      out.send(_Note('model not warmed up: $e'));
    }
    times.warm += took.elapsedMicroseconds / 1e6;
    Timer.run(next);
  }

  Timer.run(next);
}

// Background work is started from top-level functions on purpose: a closure
// made inside an instance method can carry `this` along, and Isolate.run then
// fails trying to copy the whole object graph (listeners, widgets, streams).
Future<void> _runExtract(String from, String to) =>
    Isolate.run(() => extractFileToDisk(from, to));

Future<List<HeardLine>> _runTranscribe(
  LocalModel model,
  Float32List samples,
  double offset,
) => Isolate.run(() => transcribeSamples(model, samples, offset: offset));
