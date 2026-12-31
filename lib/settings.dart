import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'edition.dart';
import 'services/account.dart';
import 'services/my_context.dart';
import 'services/record_presets.dart';
import 'services/usage.dart';
import 'languages.dart';

/// API key slots. Keys stay in Android's encrypted storage, never in plain files.
/// [openrouter] is not pasted by hand as a rule: the user signs in to
/// OpenRouter and it hands the app a key of their own (see
/// services/openrouter_auth.dart).
enum ApiKey { assemblyai, gemini, anthropic, openai, soniox, openrouter }

/// Microphone modes, in the order they are offered.
/// 'far' is the one shown as "Meeting room".
const micModes = ['far', 'auto', 'near'];

/// Recommended microphone mode, and the default: hears the whole room.
const recommendedMicMode = 'far';

/// Microphone mode for a saved [mode]. 'room' was a second meeting-room
/// mode that recorded too quietly; whoever chose it now has 'far'.
String savedMicMode(String mode) => mode == 'room' ? 'far' : mode;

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

  /// The phone's language in tests, which cannot set the real one.
  @visibleForTesting
  static String? phoneLang;

  /// The interface language in use: the phone's language when uiLang is
  /// system (English if the phone uses a language the app does not have).
  String get effectiveUiLang {
    if (uiLang != 'system') return uiLang;
    final code = phoneLang ?? PlatformDispatcher.instance.locale.languageCode;
    return uiLangs.contains(code) ? code : 'en';
  }

  /// Spoken language of meetings: auto (detected), a code in
  /// [languageCodes], or a mix of several (`vi+ja`, see [mixParts]).
  String meetingLang = 'auto';

  /// The mix of languages last chosen, offered first in the pickers.
  String mixLang = 'vi+ja';

  /// The languages a new install of the commercial edition starts with: the
  /// interface language [ui] and the next one set on the phone ([phone],
  /// best first). When these are only one, English is the other (Spanish
  /// beside English). The first is ticked, both are the mix offered first.
  static List<String> firstLangs(String ui, List<String> phone) {
    final own = {
      // An interface that follows the phone may lack the phone's language;
      // the meetings are held in it all the same.
      if (ui != 'system') ui,
      ...phone,
    }.where((l) => languageOf(l) != null).toList();
    if (own.isEmpty) own.add('en');
    return [...own, own.first == 'en' ? 'es' : 'en'].take(2).toList();
  }

  /// Until the customer picks languages, they follow the interface.
  void _startLangs() {
    final first = firstLangs(uiLang, [
      for (final l in PlatformDispatcher.instance.locales) l.languageCode,
    ]);
    if (!_prefs.containsKey('mixLang')) mixLang = mixCode(first);
    if (_prefs.containsKey('quickLang')) return;
    quickLang = first.first;
    if (!_prefs.containsKey('meetingLang')) meetingLang = quickLang;
  }

  /// Spoken language the next recording starts in: the one, or the mix,
  /// ticked last on the language board (home or recording screen).
  String quickLang = 'vi';

  /// Keeps the languages ticked on the board for the next recordings. A mix
  /// is also offered first in the other pickers. Settings shows the same
  /// language, unless a saved set of choices is in use: the set's own
  /// language then leaves the usual one alone.
  Future<void> setQuickLang(String lang) async {
    // Settings shows the same language as the home screen.
    await set('meetingLang', lang);
    await set('quickLang', lang);
    if (!presets.any((p) => p.id == lastPreset)) await set('meetingLang', lang);
    if (isMixLang(lang)) await set('mixLang', lang);
  }

  /// Language of the report: `meeting`, one language or two (see
  /// [reportLangs]).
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

  /// Speech to text: assemblyai, soniox or gemini.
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

  /// Whether the device transcribes while the live service cannot be
  /// reached, when it has the language's pack.
  bool offlineLocal = true;

  /// Commercial edition: whether meetings are transcribed and translated
  /// online where the plan includes it. Off: everything stays on the device.
  bool onlineListen = true;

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

  /// Microphone mode: far (the default, shown as "Meeting room": normal
  /// microphone with automatic gain), auto (chosen for each recording from
  /// what it hears) or near (one speaker close by).
  String micMode = recommendedMicMode;

  /// Audio quality: standard (16 kHz, small files) or high (48 kHz).
  String audioQuality = 'standard';

  /// Microphone to record from (see services/mic_devices.dart); empty: a
  /// plugged-in one by itself, else the device's own. Kept on this device.
  String micDevice = '';

  /// Record from a connected Bluetooth headset instead of the phone microphones.
  bool useBluetoothMic = false;

  /// Print the MeetNote mark on documents; see services/export_mark.dart
  /// for who may turn it off.
  bool exportMark = true;

  /// Kinds of report last sent to an AI app, newest first (ids of
  /// services/ai_prompts.dart, separated by commas).
  String aiRecent = '';

  /// Report instructions the user edited, by report id (see
  /// services/my_prompts.dart).
  Map<String, String> aiPrompts = {};

  /// Kind of report every meeting is sent with, without asking (an id of
  /// services/ai_prompts.dart); empty: ask each time.
  String aiReport = '';

  /// The AI app opened without asking, as "name|id"; empty: ask each time.
  String aiApp = '';

  /// Hints (screens/spotlight.dart) already shown on this device.
  Set<String> hintsSeen = {};

  Future<void> seeHint(String id) async {
    hintsSeen = {...hintsSeen, id};
    await _prefs.setStringList('hintsSeen', hintsSeen.toList());
  }

  /// Shows every hint once more.
  Future<void> resetHints() async {
    hintsSeen = {};
    await _prefs.remove('hintsSeen');
    notifyListeners();
  }

  /// Whether the battery optimisation guide was already shown once.
  bool batteryGuideShown = false;

  /// Extra context sent with every analysis, e.g. company or project names.
  String glossary = '';

  /// Live translation while recording: on from the start, and kept as the
  /// user last left it.
  bool liveTranslate = !isPlayEdition;

  /// Who translates live: device (the default: free, nothing said leaves it)
  /// ai, the analysis AI over the network, or live, Soniox while it
  /// transcribes.
  String translateBy = 'device';

  /// Whether live translation is done by the online AI: chosen, on the paid
  /// plan (a request for each line would use up a free key at once) and with
  /// a key.
  bool get translatesByAi =>
      !isPlayEdition && translateBy == 'ai' && !isFree && llmChain.isNotEmpty;

  /// Whether Soniox translates while it transcribes: chosen, and Soniox is
  /// the live service, with a key.
  /// In the commercial edition it always does where the plan has it, which is
  /// Premium; with Plus the device translates what Soniox heard.
  bool get translatesWhileHearing => isPlayEdition
      ? listensOnline && Account.instance.isPremium
      : translateBy == 'live' &&
            !isFree &&
            liveStt == 'soniox' &&
            hasKey(ApiKey.soniox);

  /// Commercial edition: whether a meeting that starts now is heard online.
  bool get listensOnline =>
      isPlayEdition &&
      onlineListen &&
      liveStt != 'off' &&
      Account.instance.canListen;

  /// The live service asked for: the choice in Settings, or in the
  /// commercial edition what the plan gives.
  String get liveChoice => listensOnline ? 'soniox' : liveStt;

  /// The notice about it has been read. Nothing is translated, and no pack
  /// is looked for or downloaded, before.
  bool translateNoticeSeen = false;

  /// Whether the user has decided about it, in the question before the first
  /// recording (commercial edition) or with the switch.
  bool translateAsked = false;

  /// The language the user reads: lines in other languages are translated
  /// into it, and lines in it into the meeting's other language. Empty: the
  /// language of the interface.
  String translateTo = '';

  /// How the recording screen shows translations: 'off' (under each line),
  /// 'columns' (side by side) or 'rows' (one above the other).
  String liveSplit = 'off';

  /// Whether turning live translation on opens its notice by itself.
  bool translateNotice = true;

  /// Terms with a fixed translation (services/term_pairs.dart), as JSON.
  List<String> termPairs = [];

  /// What the user confirmed about themselves and their work.
  MyContext myContext = const MyContext();

  /// Suggest updates to [myContext] every week; null until the user
  /// chooses: on for the first months, then off. Kept on this device.
  bool? contextWeekly;

  /// When suggestions were last gone through or put off on this device.
  DateTime? contextCheckedAt;

  bool contextWeeklyAt(DateTime now) =>
      contextWeekly ??
      (autoGlossary && (myContext.trialEnd?.isAfter(now) ?? false));

  static const playContextChars = 2000;

  /// Background for the AI: the user's context, then their own note.
  /// Our server counts long texts as more AI minutes and pays for them, so
  /// the commercial edition sends the latest [playContextChars] of it.
  String get contextText => [
    myContext.promptNote(maxChars: isPlayEdition ? playContextChars : null),
    glossary.trim(),
  ].where((x) => x.isNotEmpty).join('\n\n');

  /// Names and terms to listen for: the user's note, then their context.
  String get hearingText => '$glossary\n${myContext.hearing}';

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

  /// Meanings the AI wrote for terms: term -> "【reading】 meaning".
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
    } else if (!isPlayEdition) {
      if (_prefs.getKeys().isNotEmpty && meetingLang == 'auto') {
        meetingLang = mixLang;
        await _prefs.setString('meetingLang', meetingLang);
      }
      // Written on a new install too, so auto stays auto there.
      await _prefs.setString('mixLang', mixLang);
    }
    quickLang = _prefs.getString('quickLang') ?? quickLang;
    if (isPlayEdition) _startLangs();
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
    // Before micMode is read below: 'room' is no longer offered.
    if (_prefs.getString('micMode') case final mode?
        when savedMicMode(mode) != mode) {
      await _prefs.setString('micMode', savedMicMode(mode));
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
    offlineLocal = _prefs.getBool('offlineLocal') ?? offlineLocal;
    onlineListen = _prefs.getBool('onlineListen') ?? onlineListen;
    glossary = _prefs.getString('glossary') ?? glossary;
    translateAsked = _prefs.containsKey('liveTranslate');
    liveTranslate = _prefs.getBool('liveTranslate') ?? liveTranslate;
    translateTo = _prefs.getString('translateTo') ?? translateTo;
    translateBy = _prefs.getString('translateBy') ?? translateBy;
    liveSplit = _prefs.getString('liveSplit') ?? liveSplit;
    translateNotice = _prefs.getBool('translateNotice') ?? translateNotice;
    translateNoticeSeen =
        _prefs.getBool('translateNoticeSeen') ?? translateNoticeSeen;
    termPairs = _prefs.getStringList('termPairs') ?? termPairs;
    try {
      myContext = MyContext.fromJson(
        jsonDecode(_prefs.getString('myContext') ?? '{}'),
      );
    } catch (e) {
      debugPrint('my context unreadable: $e');
      myContext = const MyContext();
    }
    if (myContext.since == null) {
      myContext = myContext.withSince(DateTime.now());
      await _prefs.setString('myContext', jsonEncode(myContext.toJson()));
    }
    contextWeekly = _prefs.getBool('contextWeekly');
    contextCheckedAt = DateTime.tryParse(
      _prefs.getString('contextCheckedAt') ?? '',
    );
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
    try {
      aiPrompts = Map<String, String>.from(
        jsonDecode(_prefs.getString('aiPrompts') ?? '{}') as Map,
      );
    } catch (_) {
      aiPrompts = {};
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
    aiRecent = _prefs.getString('aiRecent') ?? '';
    aiReport = _prefs.getString('aiReport') ?? '';
    aiApp = _prefs.getString('aiApp') ?? '';
    hintsSeen = {...?_prefs.getStringList('hintsSeen')};
    exportMark = _prefs.getBool('exportMark') ?? true;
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
    micDevice = _prefs.getString('micDevice') ?? '';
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
        if (isPlayEdition) _startLangs();
      case 'meetingLang':
        meetingLang = value;
      case 'mixLang':
        mixLang = value;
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
      case 'translateTo':
        translateTo = value;
      case 'translateBy':
        translateBy = value;
      case 'liveSplit':
        liveSplit = value;
      case 'analysisMode':
        analysisMode = value;
      case 'meetingType':
        meetingType = value;
      case 'customTemplate':
        customTemplate = value;
      case 'emailTo':
        emailTo = value;
      case 'aiRecent':
        aiRecent = value;
      case 'aiReport':
        aiReport = value;
      case 'aiApp':
        aiApp = value;
      case 'lastPreset':
        lastPreset = value;
      case 'micMode':
        micMode = value;
      case 'micDevice':
        micDevice = value;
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
  /// it, so the button next to the record button shows it too.
  Future<void> setMeetingLang(String value) => setQuickLang(value);

  Future<void> setTermPairs(List<String> pairs) async {
    termPairs = pairs;
    await _prefs.setStringList('termPairs', pairs);
    notifyListeners();
  }

  Future<void> setMyContext(MyContext c) async {
    myContext = c;
    await _prefs.setString('myContext', jsonEncode(c.toJson()));
    notifyListeners();
  }

  /// Suggestions were gone through or put off: the next ones in a week.
  Future<void> setContextChecked(DateTime at) async {
    contextCheckedAt = at;
    await _prefs.setString('contextCheckedAt', at.toIso8601String());
    notifyListeners();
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

  Future<void> setAiPrompts(Map<String, String> prompts) async {
    aiPrompts = {
      for (final e in prompts.entries)
        if (e.value.trim().isNotEmpty) e.key: e.value,
    };
    await _prefs.setString('aiPrompts', jsonEncode(aiPrompts));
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
      case 'offlineLocal':
        offlineLocal = v;
      case 'onlineListen':
        onlineListen = v;
      case 'exportMark':
        exportMark = v;
      case 'liveTranslate':
        liveTranslate = v;
        translateAsked = true;
      case 'translateNotice':
        translateNotice = v;
      case 'contextWeekly':
        contextWeekly = v;
      case 'translateNoticeSeen':
        translateNoticeSeen = v;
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
    for (final p in const ['assemblyai', 'soniox', 'gemini']) {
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
    if (isPlayEdition) return listensOnline ? 'soniox' : 'local';
    if (liveStt == 'local') return 'local';
    return cloudLive;
  }

  /// Online live service that has a key: the chosen one, else the cheapest.
  /// Also the stand-in when on-device is chosen but the meeting language
  /// has no pack on the phone, so the transcript still shows live.
  String? get cloudLive {
    if (isPlayEdition) return listensOnline ? 'soniox' : null;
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
