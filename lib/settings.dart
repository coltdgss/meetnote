import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'edition.dart';
import 'services/account.dart';
import 'services/record_presets.dart';
import 'services/usage.dart';
import 'languages.dart';

/// API key slots. Keys stay in Android's encrypted storage, never in plain files.
/// [openrouter] is not pasted by hand as a rule: the user signs in to
/// OpenRouter and it hands the app a key of their own (see
/// services/openrouter_auth.dart).
enum ApiKey { assemblyai, gemini, anthropic, openai, soniox, openrouter }

/// Microphone modes, in the order they are offered.
const micModes = ['far', 'auto', 'room', 'near'];

/// Recommended microphone mode, and the default: hears voices 3-5 m away.
const recommendedMicMode = 'far';

class Settings extends ChangeNotifier {
  Settings._();
  static final Settings instance = Settings._();

  static const defaultClaudeModel = 'claude-opus-5-5';
  static const defaultGeminiModel = 'gemini-3.8-flash';
  static const defaultOpenaiModel = 'gpt-6.2-astra';

  /// OpenRouter model ids name the maker first. One OpenRouter sign-in
  /// reaches Claude, Gemini and GPT on the user's own OpenRouter credit.
  static const defaultOpenrouterModel = 'anthropic/claude-sonnet-5.5';
  static const defaultOpenrouterFastModel = 'google/gemini-3.8-flash';

  /// Faster model for the parts of a report that need less reasoning
  /// (summary, timeline, term pass). Empty means the main model.
  static const defaultClaudeFastModel = 'claude-sonnet-5-5';

  /// Gemini's cheaper model for light jobs (term pass, report parts): a
  /// fraction of Flash's price and a larger free daily quota. A model id
  /// Google no longer knows falls back to the main model by itself.
  static const defaultGeminiFastModel = 'gemini-3.5-flash-lite';

  final _secure = const FlutterSecureStorage();
  late SharedPreferences _prefs;
  final Map<ApiKey, String> _keys = {};

  /// Interface language chosen in Settings: system or a code in [uiLangs].
  String uiLang = isPlayEdition ? 'system' : 'vi';

  /// Languages the interface is translated into.
  static final uiLangs = languageCodes;

  /// The interface language in use: the phone's language when uiLang is
  /// system (English if the phone uses a language the app does not have).
  String get effectiveUiLang {
    if (uiLang != 'system') return uiLang;
    final code = PlatformDispatcher.instance.locale.languageCode;
    return uiLangs.contains(code) ? code : 'en';
  }

  /// Spoken language of meetings: auto (detected), a code in
  /// [languageCodes], or a mix of several (`vi+ja`, see [mixParts]).
  String meetingLang = 'auto';

  /// The mix of languages last chosen, offered first in the pickers.
  String mixLang = 'vi+ja';

  /// The two or three spoken languages the quick switch next to the record
  /// button goes between. The third is empty when only two are wanted.
  String quickLangA = 'vi';
  String quickLangB = 'ja';
  String quickLangC = '';

  /// The languages of the quick switch, in order, each once.
  List<String> get quickLangs =>
      {quickLangA, quickLangB, if (quickLangC.isNotEmpty) quickLangC}.toList();

  /// The two languages the quick switch starts with: the interface language
  /// [ui] and the next one set on the phone ([phone], best first). When
  /// these are only one, English is the other (Spanish beside English).
  static List<String> firstQuickLangs(String ui, List<String> phone) {
    final own = {
      // An interface that follows the phone may lack the phone's language;
      // the meetings are held in it all the same.
      if (ui != 'system') ui,
      ...phone,
    }.where((l) => languageOf(l) != null).toList();
    if (own.isEmpty) own.add('en');
    return [...own, own.first == 'en' ? 'es' : 'en'].take(2).toList();
  }

  void _startQuickLangs() {
    final first = firstQuickLangs(uiLang, [
      for (final l in PlatformDispatcher.instance.locales) l.languageCode,
    ]);
    quickLangA = first[0];
    quickLangB = first[1];
    quickLang = _prefs.getString('quickLang') ?? quickLangA;
  }

  /// Which of them the next recording starts in.
  String quickLang = 'vi';

  /// The quick-switch language after [current] (the first when [current]
  /// is none of them).
  String quickNext(String current) {
    final all = quickLangs;
    return all[(all.indexOf(current) + 1) % all.length];
  }

  /// Saves the two or three languages of the quick switch. The language the
  /// next recording starts in stays one of them.
  Future<void> setQuickLangs(List<String> langs) async {
    final all = langs.where((l) => l.isNotEmpty).toSet().toList();
    if (all.length < 2 || all.length > 3) {
      throw ArgumentError('two or three languages: $langs');
    }
    await set('quickLangA', all[0]);
    await set('quickLangB', all[1]);
    await set('quickLangC', all.length > 2 ? all[2] : '');
    if (!all.contains(quickLang)) await set('quickLang', all[0]);
  }

  /// The mix offered next to [current] while recording, for a meeting that
  /// turns out to be in more languages: the mix last chosen when [current]
  /// is part of it, else [current] with the quick-switch language.
  String mixFor(String current) {
    if (isMixLang(current)) return current;
    if (languageOf(current) == null || mixParts(mixLang).contains(current)) {
      return mixLang;
    }
    final mix = mixCode([current, ...spokenParts(quickNext(current))]);
    return isMixLang(mix) ? mix : mixLang;
  }

  /// Language of the report: a code in [languageCodes] or both
  /// (Vietnamese + Japanese).
  String outputLang = isPlayEdition ? 'meeting' : 'vi';

  /// free: only Gemini on a free AI Studio key. paid: any provider, with
  /// spending limits. Until the user picks one, it follows the keys: a key
  /// for a paid-only provider (AssemblyAI, Claude, OpenAI) means paid, so
  /// earlier installs and someone who enters such a key keep using it.
  String get plan =>
      _plan ??
      (hasKey(ApiKey.assemblyai) ||
              hasKey(ApiKey.anthropic) ||
              hasKey(ApiKey.openai) ||
              hasKey(ApiKey.openrouter)
          ? 'paid'
          : 'free');
  String? _plan;

  /// Speech to text: assemblyai or gemini.
  String sttProvider = 'assemblyai';

  /// Live transcription while recording: local (on device, the default:
  /// offline and free), gemini, assemblyai, soniox or off.
  String liveStt = 'local';

  /// Summary and logic analysis: claude, gemini, openai or openrouter.
  String llmProvider = 'claude';

  String claudeModel = defaultClaudeModel;
  String geminiModel = defaultGeminiModel;
  String openaiModel = defaultOpenaiModel;
  String claudeFastModel = defaultClaudeFastModel;
  String geminiFastModel = defaultGeminiFastModel;
  String openaiFastModel = '';
  String openrouterModel = defaultOpenrouterModel;
  String openrouterFastModel = defaultOpenrouterFastModel;

  /// Fast report: the analysis is split into parts that run at the same
  /// time and show as each one finishes; the lighter parts use the fast
  /// model. The free plan keeps one request to save its daily quota.
  bool fastReport = true;

  /// While a meeting is transcribed live, let the fast model go through it
  /// every 10 minutes: terms, mishearings, names and a draft summary, so
  /// little is left to do when the meeting ends.
  bool liveNotes = true;

  /// When the analysis AI fails (no credit, wrong key, quota, overloaded),
  /// try the other AIs that have a key instead of stopping.
  bool llmAutoSwitch = true;

  /// Show tips for what is missing (language pack, space, network, AI key,
  /// limits) with a button to the fix.
  bool readyTips = true;

  /// When the choices that habits can also suggest (see
  /// services/record_habits.dart) were last picked by the user: only
  /// meetings recorded after that count as a habit.
  static const _habitKeys = {'meetingLang', 'outputLang', 'meetingType'};
  final Map<String, DateTime> _pickedAt = {};

  /// When the user last picked setting [name], if known.
  DateTime? pickedAt(String name) => _pickedAt[name];

  /// Analysis depth: quick, deep or expert.
  String analysisMode = 'deep';

  /// Kind of meeting, which tunes what the analysis looks for.
  String meetingType = 'general';

  /// The user's own summary template, used for meetings of type 'custom'.
  String customTemplate = '';

  /// Remove the audio of meetings older than this many days from the
  /// device once it is backed up on Drive; 0 keeps it.
  int audioKeepDays = 0;

  /// Who the minutes were last emailed to, offered again next time.
  String emailTo = '';

  /// Name meetings and list their people from the calendar event they were
  /// recorded in.
  bool calendarLink = false;

  /// Start transcription and analysis as soon as a recording stops.
  bool autoProcess = true;

  /// Show the setup sheet (type, languages, sound, project) with choices
  /// suggested from past meetings before each recording starts.
  bool askBeforeRecord = true;

  /// Recording setups saved under a name, oldest first. Kept on this device
  /// only: the microphone mode depends on it.
  List<RecordPreset> presets = [];

  /// Id of the set the last recording was started with; empty for none.
  String lastPreset = '';

  /// Ask, before each recording, whether everyone agreed to be recorded.
  bool consentCheck = true;

  /// Version of the terms of use and privacy policy the user accepted on
  /// the first-run screen (0: never), and when (see lib/legal.dart).
  int legalAccepted = 0;
  DateTime? legalAcceptedAt;

  /// Recognise saved people by their voice after transcription.
  bool voiceMatch = voicePrintsAllowed;

  /// Microphone mode: far (the default), auto (chosen for each recording
  /// from what it hears),
  /// room (far-field, whole table), far (normal microphone with automatic
  /// gain, voices 3-5 m away) or near (one speaker close by).
  String micMode = recommendedMicMode;

  /// Audio quality: standard (16 kHz, small files) or high (48 kHz).
  String audioQuality = 'standard';

  /// Record from a connected Bluetooth headset instead of the phone microphones.
  bool useBluetoothMic = false;

  /// Whether the battery optimisation guide was already shown once.
  bool batteryGuideShown = false;

  /// Extra context sent with every analysis, e.g. company or project names.
  String glossary = '';

  /// Let the app find names and terms in each meeting, fix clear mishearings
  /// and remember the terms for later recordings.
  bool autoGlossary = true;

  /// Terms learned from earlier meetings, newest first.
  List<String> learnedTerms = [];

  static const maxLearnedTerms = 300;

  /// Transcript fixes learned from the user's edits: wrong -> right.
  Map<String, String> learnedFixes = {};

  /// Names the user gave to speakers, newest first.
  List<String> knownPeople = [];

  /// The user's feedback on earlier reports, newest first.
  List<String> lessons = [];

  /// Vietnamese meanings the AI wrote for terms: term -> "【reading】 meaning".
  Map<String, String> termMeanings = {};

  static const maxMeanings = 500;
  static const maxLearnedFixes = 200;
  static const maxPeople = 100;
  static const maxLessons = 30;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    uiLang = _prefs.getString('uiLang') ?? uiLang;
    meetingLang = _prefs.getString('meetingLang') ?? meetingLang;
    // Before mixes could be chosen, auto meant Vietnamese mixed with
    // Japanese: an install from then keeps that.
    final mix = _prefs.getString('mixLang');
    if (mix != null && isMixLang(mix)) {
      mixLang = mix;
    } else {
      if (_prefs.getKeys().isNotEmpty && meetingLang == 'auto') {
        meetingLang = mixLang;
        await _prefs.setString('meetingLang', meetingLang);
      }
      // Written on a new install too, so auto stays auto there.
      await _prefs.setString('mixLang', mixLang);
    }
    if (isPlayEdition && !_prefs.containsKey('quickLangA')) {
      _startQuickLangs();
      if (mix == null) {
        mixLang = '$quickLangA+$quickLangB';
        await _prefs.setString('mixLang', mixLang);
      }
    }
    quickLangA = _prefs.getString('quickLangA') ?? quickLangA;
    quickLangB = _prefs.getString('quickLangB') ?? quickLangB;
    quickLangC = _prefs.getString('quickLangC') ?? quickLangC;
    quickLang = _prefs.getString('quickLang') ?? quickLang;
    outputLang = _prefs.getString('outputLang') ?? outputLang;
    _plan = _prefs.getString('plan');
    sttProvider = _prefs.getString('sttProvider') ?? sttProvider;
    llmProvider = _prefs.getString('llmProvider') ?? llmProvider;
    liveStt = _prefs.getString('liveStt') ?? liveStt;
    // On device became the default (20/12): phones still on the old
    // default, Gemini, move to it once. A later choice is kept.
    if (_prefs.getBool('liveLocalDefault') != true) {
      if (liveStt == 'gemini') {
        liveStt = 'local';
        await _prefs.setString('liveStt', liveStt);
      }
      await _prefs.setBool('liveLocalDefault', true);
    }
    claudeModel = _prefs.getString('claudeModel') ?? claudeModel;
    geminiModel = _prefs.getString('geminiModel') ?? geminiModel;
    openaiModel = _prefs.getString('openaiModel') ?? openaiModel;
    claudeFastModel = _prefs.getString('claudeFastModel') ?? claudeFastModel;
    geminiFastModel = _prefs.getString('geminiFastModel') ?? geminiFastModel;
    openaiFastModel = _prefs.getString('openaiFastModel') ?? openaiFastModel;
    openrouterModel = _prefs.getString('openrouterModel') ?? openrouterModel;
    openrouterFastModel =
        _prefs.getString('openrouterFastModel') ?? openrouterFastModel;
    fastReport = _prefs.getBool('fastReport') ?? fastReport;
    liveNotes = _prefs.getBool('liveNotes') ?? liveNotes;
    llmAutoSwitch = _prefs.getBool('llmAutoSwitch') ?? llmAutoSwitch;
    readyTips = _prefs.getBool('readyTips') ?? readyTips;
    glossary = _prefs.getString('glossary') ?? glossary;
    autoGlossary = _prefs.getBool('autoGlossary') ?? autoGlossary;
    learnedTerms = _prefs.getStringList('learnedTerms') ?? learnedTerms;
    knownPeople = _prefs.getStringList('knownPeople') ?? knownPeople;
    lessons = _prefs.getStringList('lessons') ?? lessons;
    try {
      learnedFixes = Map<String, String>.from(
        jsonDecode(_prefs.getString('learnedFixes') ?? '{}') as Map,
      );
    } catch (_) {
      learnedFixes = {};
    }
    try {
      termMeanings = Map<String, String>.from(
        jsonDecode(_prefs.getString('termMeanings') ?? '{}') as Map,
      );
    } catch (_) {
      termMeanings = {};
    }
    _pickedAt.clear();
    for (final k in _habitKeys) {
      final at = _prefs.getInt('pickedAt_$k');
      if (at != null) _pickedAt[k] = DateTime.fromMillisecondsSinceEpoch(at);
    }
    try {
      presets = [
        for (final j in jsonDecode(_prefs.getString('presets') ?? '[]') as List)
          RecordPreset.fromJson(Map<String, dynamic>.from(j as Map)),
      ];
    } catch (e) {
      debugPrint('saved recording setups unreadable: $e');
      presets = [];
    }
    lastPreset = _prefs.getString('lastPreset') ?? '';
    analysisMode = _prefs.getString('analysisMode') ?? analysisMode;
    meetingType = _prefs.getString('meetingType') ?? meetingType;
    customTemplate = _prefs.getString('customTemplate') ?? customTemplate;
    emailTo = _prefs.getString('emailTo') ?? emailTo;
    audioKeepDays = _prefs.getInt('audioKeepDays') ?? audioKeepDays;
    autoProcess = _prefs.getBool('autoProcess') ?? autoProcess;
    askBeforeRecord = _prefs.getBool('askBeforeRecord') ?? askBeforeRecord;
    consentCheck = _prefs.getBool('consentCheck') ?? consentCheck;
    legalAccepted = _prefs.getInt('legalAccepted') ?? 0;
    legalAcceptedAt = DateTime.tryParse(
      _prefs.getString('legalAcceptedAt') ?? '',
    );
    calendarLink = _prefs.getBool('calendarLink') ?? calendarLink;
    voiceMatch =
        voicePrintsAllowed && (_prefs.getBool('voiceMatch') ?? voiceMatch);
    micMode = _prefs.getString('micMode') ?? micMode;
    audioQuality = _prefs.getString('audioQuality') ?? audioQuality;
    useBluetoothMic = _prefs.getBool('useBluetoothMic') ?? useBluetoothMic;
    batteryGuideShown =
        _prefs.getBool('batteryGuideShown') ?? batteryGuideShown;
    for (final k in ApiKey.values) {
      try {
        final v = await _secure.read(key: 'key_${k.name}');
        if (v != null && v.isNotEmpty) _keys[k] = v;
      } catch (e) {
        // A key restored onto another phone (backup, Smart Switch) cannot be
        // decrypted there. Drop it so the app still opens; the user enters
        // the key again in Settings.
        debugPrint('api key ${k.name} unreadable: $e');
        try {
          await _secure.delete(key: 'key_${k.name}');
        } catch (_) {}
      }
    }
    final usage = Usage.instance;
    usage.geminiIsFree = () => plan == 'free';
    await usage.load();
    notifyListeners();
  }

  /// The commercial edition uses no keys of the user's.
  String? key(ApiKey k) => isPlayEdition ? null : _keys[k];
  bool hasKey(ApiKey k) => (key(k) ?? '').isNotEmpty;

  Future<void> setKey(ApiKey k, String value) async {
    final v = value.trim();
    if (v.isEmpty) {
      _keys.remove(k);
      await _secure.delete(key: 'key_${k.name}');
    } else {
      _keys[k] = v;
      await _secure.write(key: 'key_${k.name}', value: v);
    }
    notifyListeners();
  }

  Future<void> set(String name, String value) async {
    switch (name) {
      case 'uiLang':
        uiLang = value;
        // Until the customer picks languages, they follow the interface.
        if (isPlayEdition && !_prefs.containsKey('quickLangA')) {
          _startQuickLangs();
        }
      case 'meetingLang':
        meetingLang = value;
      case 'mixLang':
        mixLang = value;
      case 'quickLangA':
        quickLangA = value;
      case 'quickLangB':
        quickLangB = value;
      case 'quickLangC':
        quickLangC = value;
      case 'quickLang':
        quickLang = value;
      case 'outputLang':
        outputLang = value;
      case 'plan':
        _plan = value;
      case 'sttProvider':
        sttProvider = value;
      case 'llmProvider':
        llmProvider = value;
      case 'liveStt':
        liveStt = value;
      case 'claudeModel':
        claudeModel = value.trim().isEmpty ? defaultClaudeModel : value.trim();
      case 'geminiModel':
        geminiModel = value.trim().isEmpty ? defaultGeminiModel : value.trim();
      case 'openaiModel':
        openaiModel = value.trim().isEmpty ? defaultOpenaiModel : value.trim();
      case 'claudeFastModel':
        claudeFastModel = value.trim();
      case 'geminiFastModel':
        geminiFastModel = value.trim();
      case 'openaiFastModel':
        openaiFastModel = value.trim();
      case 'openrouterModel':
        openrouterModel = value.trim().isEmpty
            ? defaultOpenrouterModel
            : value.trim();
      case 'openrouterFastModel':
        openrouterFastModel = value.trim();
      case 'glossary':
        glossary = value;
      case 'analysisMode':
        analysisMode = value;
      case 'meetingType':
        meetingType = value;
      case 'customTemplate':
        customTemplate = value;
      case 'emailTo':
        emailTo = value;
      case 'lastPreset':
        lastPreset = value;
      case 'micMode':
        micMode = value;
      case 'audioQuality':
        audioQuality = value;
      default:
        throw ArgumentError('Unknown setting $name');
    }
    await _prefs.setString(name, value);
    if (_habitKeys.contains(name)) {
      final now = DateTime.now();
      _pickedAt[name] = now;
      await _prefs.setInt('pickedAt_$name', now.millisecondsSinceEpoch);
    }
    notifyListeners();
  }

  /// The spoken language picked in Settings: the next recording starts in
  /// it, so the quick switch next to the record button moves to it too.
  Future<void> setMeetingLang(String value) async {
    await set('meetingLang', value);
    await set('quickLang', value);
  }

  /// Puts new terms first, drops duplicates (ignoring case) and keeps the
  /// list at [maxLearnedTerms].
  Future<void> learnTerms(Iterable<String> terms) =>
      setLearnedTerms([...terms, ...learnedTerms]);

  Future<void> setLearnedTerms(Iterable<String> terms) async {
    final seen = <String>{};
    learnedTerms = [
      for (final raw in terms)
        if (raw.trim().isNotEmpty && seen.add(raw.trim().toLowerCase()))
          raw.trim(),
    ].take(maxLearnedTerms).toList();
    await _prefs.setStringList('learnedTerms', learnedTerms);
    notifyListeners();
  }

  List<String> _dedupe(Iterable<String> items, int max) {
    final seen = <String>{};
    return [
      for (final raw in items)
        if (raw.trim().isNotEmpty && seen.add(raw.trim().toLowerCase()))
          raw.trim(),
    ].take(max).toList();
  }

  /// Adds or replaces a fix; the newest fixes are kept.
  Future<void> learnFix(String wrong, String right) {
    final next = Map<String, String>.from(learnedFixes)..remove(wrong);
    next[wrong] = right;
    return setLearnedFixes(next);
  }

  Future<void> setLearnedFixes(Map<String, String> fixes) async {
    final entries = fixes.entries
        .where((e) => e.key.trim().isNotEmpty && e.value.trim().isNotEmpty)
        .toList();
    learnedFixes = {
      for (final e in entries.skip(
        entries.length > maxLearnedFixes ? entries.length - maxLearnedFixes : 0,
      ))
        e.key.trim(): e.value.trim(),
    };
    await _prefs.setString('learnedFixes', jsonEncode(learnedFixes));
    notifyListeners();
  }

  /// Keeps meanings already saved (the user may have edited them) and adds
  /// new ones; the newest [maxMeanings] are kept.
  Future<void> learnMeanings(Map<String, String> meanings) {
    if (meanings.isEmpty) return Future.value();
    return setTermMeanings({...meanings, ...termMeanings});
  }

  Future<void> setTermMeanings(Map<String, String> meanings) async {
    final entries = meanings.entries
        .where((e) => e.key.trim().isNotEmpty && e.value.trim().isNotEmpty)
        .toList();
    termMeanings = {
      for (final e in entries.take(maxMeanings)) e.key.trim(): e.value.trim(),
    };
    await _prefs.setString('termMeanings', jsonEncode(termMeanings));
    notifyListeners();
  }

  /// Adds [p], or replaces the set with its id.
  Future<void> savePreset(RecordPreset p) => _setPresets(
    presets.any((x) => x.id == p.id)
        ? [for (final x in presets) x.id == p.id ? p : x]
        : [...presets, p],
  );

  Future<void> deletePreset(String id) => _setPresets([
    for (final x in presets)
      if (x.id != id) x,
  ]);

  Future<void> _setPresets(List<RecordPreset> list) async {
    presets = list;
    await _prefs.setString('presets', jsonEncode(presets));
    notifyListeners();
  }

  Future<void> learnPeople(Iterable<String> names) =>
      setKnownPeople([...names, ...knownPeople]);

  Future<void> setKnownPeople(Iterable<String> names) async {
    knownPeople = _dedupe(names, maxPeople);
    await _prefs.setStringList('knownPeople', knownPeople);
    notifyListeners();
  }

  Future<void> addLesson(String lesson) => setLessons([lesson, ...lessons]);

  Future<void> setLessons(Iterable<String> items) async {
    lessons = _dedupe(items, maxLessons);
    await _prefs.setStringList('lessons', lessons);
    notifyListeners();
  }

  Future<void> setAudioKeepDays(int v) async {
    audioKeepDays = v;
    await _prefs.setInt('audioKeepDays', v);
    notifyListeners();
  }

  Future<void> setAutoProcess(bool v) => setBool('autoProcess', v);

  /// Keeps that the user accepted [version] of the terms and privacy
  /// policy now, with every earlier acceptance in 'legalHistory'.
  Future<void> acceptLegal(int version, {DateTime? at}) async {
    final now = at ?? DateTime.now();
    legalAccepted = version;
    legalAcceptedAt = now;
    final history = _prefs.getStringList('legalHistory') ?? [];
    await _prefs.setStringList('legalHistory', [
      ...history,
      'v$version ${now.toIso8601String()}',
    ]);
    await _prefs.setInt('legalAccepted', version);
    await _prefs.setString('legalAcceptedAt', now.toIso8601String());
    notifyListeners();
  }

  Future<void> setBool(String name, bool v) async {
    switch (name) {
      case 'calendarLink':
        calendarLink = v;
      case 'autoProcess':
        autoProcess = v;
      case 'askBeforeRecord':
        askBeforeRecord = v;
      case 'consentCheck':
        consentCheck = v;
      case 'useBluetoothMic':
        useBluetoothMic = v;
      case 'batteryGuideShown':
        batteryGuideShown = v;
      case 'autoGlossary':
        autoGlossary = v;
      case 'voiceMatch':
        voiceMatch = v;
      case 'fastReport':
        fastReport = v;
      case 'liveNotes':
        liveNotes = v;
      case 'llmAutoSwitch':
        llmAutoSwitch = v;
      case 'readyTips':
        readyTips = v;
      default:
        throw ArgumentError('Unknown setting $name');
    }
    await _prefs.setBool(name, v);
    notifyListeners();
  }

  /// Whether the user's own free Gemini key does everything (never in the
  /// commercial edition, where [Account] holds the plan).
  bool get isFree => !isPlayEdition && plan == 'free';

  /// Speech-to-text provider actually used: Gemini in free mode; otherwise
  /// the chosen one, or the other one when only its key was entered.
  String get effectiveStt {
    if (isPlayEdition) return 'local';
    if (isFree) return 'gemini';
    if (hasKey(keyFor(sttProvider))) return sttProvider;
    for (final p in const ['assemblyai', 'gemini']) {
      if (hasKey(keyFor(p))) return p;
    }
    return sttProvider;
  }

  /// Live transcription provider in use, or null when it is off or its key
  /// is missing (the meeting is then transcribed after recording, as before).
  /// Free mode only has Gemini.
  /// On device (`local`) needs no key; whether the meeting's language pack
  /// is installed is checked when recording starts.
  String? get effectiveLive {
    if (liveStt == 'off') return null;
    if (liveStt == 'local' || isPlayEdition) return 'local';
    return cloudLive;
  }

  /// Online live service that has a key: the chosen one, else the cheapest.
  /// Also the stand-in when on-device is chosen but the meeting language
  /// has no pack on the phone, so the transcript still shows live.
  String? get cloudLive {
    if (isFree) return hasKey(ApiKey.gemini) ? 'gemini' : null;
    const cloud = {'soniox', 'assemblyai', 'gemini'};
    if (cloud.contains(liveStt) && hasKey(keyFor(liveStt))) return liveStt;
    // The chosen service has no key: the cheapest one that has a key
    // (Soniox ~\$0.12/h, AssemblyAI ~\$0.30/h, Gemini ~\$0.70/h).
    for (final p in const ['soniox', 'assemblyai', 'gemini']) {
      if (hasKey(keyFor(p))) return p;
    }
    return null;
  }

  /// Whether a limit the user set (budget, credit) is used up for the
  /// online live service, so it must not be started.
  bool get liveOverLimit {
    final p = cloudLive;
    return p != null && Usage.instance.overLimit(p, free: isFree);
  }

  /// Order in which the other analysis providers are tried: the free and
  /// cheaper ones first. OpenRouter comes last: it reaches the same models
  /// at about the same price, so it is the spare when the others fail.
  static const llmOrder = ['gemini', 'openai', 'claude', 'openrouter'];

  /// Analysis provider actually used first, picked the same way.
  String get effectiveLlm =>
      llmChain.firstOrNull ?? (isFree ? 'gemini' : llmProvider);

  /// Analysis providers to try, in order: the chosen one, then (with
  /// [llmAutoSwitch]) every other one that has a key. Free mode only has
  /// Gemini.
  List<String> get llmChain {
    if (isPlayEdition) return const [managedProvider];
    if (isFree) return [if (hasKey(ApiKey.gemini)) 'gemini'];
    final withKey = <String>{
      for (final p in [llmProvider, ...llmOrder])
        if (hasKey(keyFor(p))) p,
    }.toList();
    return llmAutoSwitch ? withKey : withKey.take(1).toList();
  }

  static ApiKey keyFor(String provider) => switch (provider) {
    'gemini' => ApiKey.gemini,
    'openai' => ApiKey.openai,
    'assemblyai' => ApiKey.assemblyai,
    'soniox' => ApiKey.soniox,
    'openrouter' => ApiKey.openrouter,
    _ => ApiKey.anthropic,
  };

  /// The key the speech-to-text provider in use needs.
  ApiKey get sttKey => keyFor(effectiveStt);

  /// The key the analysis provider in use needs.
  ApiKey get llmKey => keyFor(effectiveLlm);

  String modelFor(String provider) => switch (provider) {
    'gemini' => geminiModel,
    'openai' => openaiModel,
    'claude' => claudeModel,
    'openrouter' => openrouterModel,
    _ => '',
  };

  /// Model for the lighter jobs: the fast model when fast report is on and
  /// one is set, otherwise the main model.
  String fastModelFor(String provider) {
    final fast = switch (provider) {
      'gemini' => geminiFastModel,
      'openai' => openaiFastModel,
      'claude' => claudeFastModel,
      'openrouter' => openrouterFastModel,
      _ => '',
    };
    return fastReport && fast.isNotEmpty ? fast : modelFor(provider);
  }

  /// Whether notes are made while recording: on the paid plan only, since
  /// they take about 6 requests an hour, and only with an analysis key.
  bool get liveNotesOn =>
      liveNotes &&
      !isFree &&
      llmChain.isNotEmpty &&
      (!isPlayEdition ||
          ((Account.instance.state?.liveNotes ?? false) &&
              !Account.instance.outOfMinutes));

  /// Whether the report is written in parts (big picture, parts, final
  /// pass). On the free plan the parts run one by one (see Pipeline).
  bool get splitReport => fastReport;

  /// List-price cost of one hour of meeting for [provider] in the roles it
  /// has now (speech to text, analysis or both).
  double listCostPerHour(String provider) {
    var c = 0.0;
    if (effectiveStt == provider) {
      c += defaultCostPerHour(provider, modelFor(provider), 'stt');
    }
    if (effectiveLlm == provider) {
      c += defaultCostPerHour(provider, modelFor(provider), 'llm');
    }
    return c;
  }

  /// Estimated cost of one hour of meeting with the providers in use.
  double costPerHour() => {
    effectiveStt,
    effectiveLlm,
  }.fold(0.0, (a, p) => a + Usage.instance.costPerHour(p, listCostPerHour(p)));
}
