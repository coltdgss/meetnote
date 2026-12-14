import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import 'i18n.dart';
import 'legal.dart';
import 'recorder.dart';
import 'screens/home.dart';
import 'screens/legal_screens.dart';
import 'screens/setup_screens.dart';
import 'settings.dart';
import 'words.dart';
import 'stats.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  initKeepAlive();
  registerModelLicenses();
  await Settings.init();
  Words.load();
  Stats.load();
  _countCrashes();
  await I18n.load(Settings.uiLanguage);
  await Store.init();
  // Trash older than 30 days is removed; nothing else is deleted by itself.
  await Store.i.purgeOldTrash();
  final accepted = await Legal.accepted();
  runApp(LiteApp(accepted: accepted));
}

/// When the user turned statistics on, counts crashes by kind only (the
/// message is never kept). The usual error handling still runs.
void _countCrashes() {
  final flutter = FlutterError.onError;
  FlutterError.onError = (d) {
    Stats.error('crash', d.exception);
    flutter?.call(d);
  };
  final platform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (e, st) {
    Stats.error('crash', e);
    return platform?.call(e, st) ?? false;
  };
}

/// First start goes: display language, then privacy and terms, then the
/// setup guide, then the meeting list. Later starts go straight to the list.
enum _Stage { language, legal, setup, home }

class LiteApp extends StatefulWidget {
  const LiteApp({super.key, required this.accepted});
  final bool accepted;
  @override
  State<LiteApp> createState() => _LiteAppState();
}

class _LiteAppState extends State<LiteApp> {
  late _Stage _stage = !widget.accepted
      ? (Settings.setupSeen ? _Stage.legal : _Stage.language)
      : (Settings.setupSeen ? _Stage.home : _Stage.setup);

  Widget _screen() => switch (_stage) {
        _Stage.language =>
          FirstLanguageScreen(onDone: () => setState(() => _stage = _Stage.legal)),
        _Stage.legal => WelcomeScreen(
            onAccepted: () => setState(
              () => _stage = Settings.setupSeen ? _Stage.home : _Stage.setup,
            ),
          ),
        _Stage.setup => SetupScreen(
            firstRun: true,
            onDone: () => setState(() => _stage = _Stage.home),
          ),
        _Stage.home => const WithForegroundTask(child: HomeScreen()),
      };

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xff1f4e79);
    return ValueListenableBuilder<String>(
      valueListenable: I18n.current,
      builder: (context, code, _) => MaterialApp(
        key: ValueKey(code),
        title: 'MeetNote Lite',
        debugShowCheckedModeBanner: false,
        locale: Locale(code),
        supportedLocales: [for (final l in uiLanguages) Locale(l.code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
          ),
        ),
        home: _screen(),
      ),
    );
  }
}
