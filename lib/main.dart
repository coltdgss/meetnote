import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'brand.dart';
import 'l10n.dart';
import 'platform.dart';
import 'screens/home_screen.dart';
import 'screens/meeting_screen.dart';
import 'services/app_log.dart';
import 'services/notify.dart';
import 'services/recorder.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw behind the status and gesture bars (default on Android 15+).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Color(0x00000000),
      statusBarColor: Color(0x00000000),
    ),
  );
  await bootstrap();
  runApp(const MeetNoteApp());
  // A tapped "report ready" or "failed" notification opens that meeting.
  Notify.onOpen = openMeeting;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final r = await Notify.launchMeeting();
    if (r != null) openMeeting(r.id, share: r.share);
  });
}

final navigatorKey = GlobalKey<NavigatorState>();

void openMeeting(String id, {bool share = false}) {
  navigatorKey.currentState?.push(
    MaterialPageRoute(
      builder: (_) => MeetingScreen(meetingId: id, shareOnOpen: share),
    ),
  );
}

/// Shared start-up, also used by the integration test.
Future<void> bootstrap() async {
  // The app's own log, for bug reports (Settings > About).
  await AppLog.instance.start();
  if (isAndroid) {
    FlutterForegroundTask.initCommunicationPort();
    initForegroundService();
    Notify.init();
  }
  if (isDesktop) {
    // Android and iOS have SQLite built in; on a computer it comes with the app.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await Settings.instance.load();
}

class MeetNoteApp extends StatelessWidget {
  const MeetNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        title: t('app_title'),
        debugShowCheckedModeBanner: false,
        locale: Locale(Settings.instance.effectiveUiLang),
        supportedLocales: const [Locale('vi'), Locale('ja'), Locale('en')],
        // Material, Cupertino and Widgets strings for vi, ja and en.
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: Brand.theme(Brightness.light),
        darkTheme: Brand.theme(Brightness.dark),
        // Keeps the app alive with the recording notification when minimised.
        home: isAndroid
            ? const WithForegroundTask(child: HomeScreen())
            : const HomeScreen(),
      ),
    );
  }
}
