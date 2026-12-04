import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'screens/home_screen.dart';
import 'services/recorder.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await bootstrap();
  runApp(const MeetNoteApp());
}

/// Shared start-up, also used by the integration test.
Future<void> bootstrap() async {
  FlutterForegroundTask.initCommunicationPort();
  initForegroundService();
  await Settings.instance.load();
}

class MeetNoteApp extends StatelessWidget {
  const MeetNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Settings.instance,
      builder: (context, _) => MaterialApp(
        title: t('app_title'),
        debugShowCheckedModeBanner: false,
        locale: Locale(Settings.instance.uiLang),
        supportedLocales: const [Locale('vi'), Locale('ja')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF2F5D8A),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorSchemeSeed: const Color(0xFF2F5D8A),
          brightness: Brightness.dark,
          useMaterial3: true,
        ),
        // Keeps the app alive with the recording notification when minimised.
        home: const WithForegroundTask(child: HomeScreen()),
      ),
    );
  }
}
