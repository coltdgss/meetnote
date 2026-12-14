import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import 'legal.dart';
import 'recorder.dart';
import 'screens/home.dart';
import 'screens/legal_screens.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  initKeepAlive();
  registerModelLicenses();
  await Store.init();
  // Trash older than 30 days is removed; nothing else is deleted by itself.
  await Store.i.purgeOldTrash();
  final accepted = await Legal.accepted();
  runApp(LiteApp(accepted: accepted));
}

class LiteApp extends StatefulWidget {
  const LiteApp({super.key, required this.accepted});
  final bool accepted;
  @override
  State<LiteApp> createState() => _LiteAppState();
}

class _LiteAppState extends State<LiteApp> {
  late bool _accepted = widget.accepted;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xff1f4e79);
    return MaterialApp(
      title: 'MeetNote Lite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
      ),
      home: _accepted
          ? const WithForegroundTask(child: HomeScreen())
          : WelcomeScreen(onAccepted: () => setState(() => _accepted = true)),
    );
  }
}
