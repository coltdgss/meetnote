import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';

import 'recorder.dart';
import 'screens/home.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  initKeepAlive();
  await Store.init();
  // Trash older than 30 days is removed; nothing else is deleted by itself.
  await Store.i.purgeOldTrash();
  runApp(const LiteApp());
}

class LiteApp extends StatelessWidget {
  const LiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xff1f4e79);
    return MaterialApp(
      title: 'MeetNote Lite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
      ),
      home: const WithForegroundTask(child: HomeScreen()),
    );
  }
}
