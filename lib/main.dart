import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'brand.dart';
import 'edition.dart';
import 'l10n.dart';
import 'platform.dart';
import 'screens/broken_part.dart';
import 'screens/desktop_frame.dart';
import 'screens/due_dialog.dart';
import 'screens/home_screen.dart';
import 'screens/meeting_screen.dart';
import 'screens/plan_notice.dart';
import 'screens/plans_screen.dart' show startCommerce;
import 'screens/ready_tips.dart';
import 'screens/recording_host.dart';
import 'services/ai_translator.dart';
import 'services/app_log.dart';
import 'services/meeting_alarms.dart';
import 'services/notify.dart';
import 'services/pipeline.dart';
import 'services/prep_store.dart';
import 'services/recorder.dart';
import 'services/reminders.dart';
import 'services/upcoming.dart';
import 'settings.dart';
import 'languages.dart';
import 'legal.dart';
import 'screens/legal_screen.dart';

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
  if (kReleaseMode) ErrorWidget.builder = brokenPart;
  await bootstrap();
  runApp(const MeetNoteApp());
  // A tapped "report ready" or "failed" notification opens that meeting.
  Notify.onOpen = openMeeting;
  Notify.onPrep = openPrepared;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await Notify.openLaunched();
  });
}

final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// A meeting finished processing in the background: says so with a toast
/// wherever the user is in the app (outside it, a notification does).
void _onProcessed(PipelineResult r) {
  if (!Notify.appVisible || MeetingScreen.openIds.contains(r.id)) return;
  final title = r.title.startsWith('#') ? '' : r.title;
  final text = r.ok
      ? t('toast_done')
      : '${t('toast_failed')} ${r.error}'
            '${r.retrying ? '\n${t('notif_retry_online')}' : ''}';
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(title.isEmpty ? text : '$text\n$title'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: t('view'),
          onPressed: () => openMeeting(r.id),
        ),
      ),
    );
}

void openMeeting(String id, {bool share = false}) {
  // Nothing opens over the terms the user still has to accept.
  if (!legalAccepted()) return;
  navigatorKey.currentState?.push(
    MaterialPageRoute(
      builder: (_) => MeetingScreen(meetingId: id, shareOnOpen: share),
    ),
  );
}

/// A reminder of a prepared meeting was tapped, or came up while the app is
/// open on a computer: shows the meeting, or records it at once.
Future<void> openPrepared(String id, {bool record = false}) async {
  if (!legalAccepted()) return;
  await PrepStore.instance.load();
  final p = PrepStore.instance.preps.where((x) => x.id == id).firstOrNull;
  final context = navigatorKey.currentContext;
  // Deleted or recorded since, or something is being recorded now.
  if (p == null || p.used || context == null || !context.mounted) return;
  if (RecordingHost.instance.active) return;
  if (record && isDue(p, DateTime.now())) {
    MeetingAlarms.instance.toRecord.value = p;
    return;
  }
  await showDueMeeting(context, p);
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
    Notify.init();
    // Android and iOS have SQLite built in; on a computer it comes with the app.
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  await Settings.instance.load();
  applyTranslateEngine();
  Settings.instance.addListener(applyTranslateEngine);
  if (isPlayEdition) {
    await startCommerce();
    PlanNotice.instance.attach(navigatorKey);
  }
  // Packs the user chose to download once on Wi-Fi.
  unawaited(WifiPackQueue.start());
  // Before the app's pages, so back on the recording screen hides it.
  RecordingHost.instance.attach();
  unawaited(Reminders.instance.attach());
  MeetingAlarms.instance.onDue = (p) => openPrepared(p.id);
  unawaited(MeetingAlarms.instance.attach());
  Pipeline.instance.finished.listen(_onProcessed);
}

class MeetNoteApp extends StatelessWidget {
  const MeetNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        title: t('app_title'),
        debugShowCheckedModeBanner: false,
        locale: localeOf(Settings.instance.effectiveUiLang),
        supportedLocales: [for (final code in languageCodes) localeOf(code)],
        // Material, Cupertino and Widgets strings for every interface language.
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: Brand.theme(Brightness.light),
        darkTheme: Brand.theme(Brightness.dark),
        // A recording goes on while the user looks at other pages.
        builder: (context, child) => DesktopFrame(
          navigatorKey: navigatorKey,
          child: RecordingFrame(child: child ?? const SizedBox()),
        ),
        // Keeps the app alive with the recording notification when minimised.
        // The terms of use and privacy policy come first, and again when
        // they change.
        home: !legalAccepted()
            ? const LegalAcceptScreen()
            : isAndroid
            ? const WithForegroundTask(child: HomeScreen())
            : const HomeScreen(),
      ),
    );
  }
}
