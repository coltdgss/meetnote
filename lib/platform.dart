/// What differs between the phone app and the Windows app.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Android phones and tablets: foreground service, battery settings,
/// Google sign-in and Android's own audio decoder.
bool get isAndroid => Platform.isAndroid;

/// Windows (and other computers): no notification service or battery
/// settings, and data lives in its own folder under Documents.
bool get isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Directory? _docs;

/// Where meetings, people and projects are kept. On Android this is the
/// app's private documents folder. On a computer the system "Documents"
/// folder is shared with everything else, so the app keeps its own
/// "MeetNote" folder inside it.
Future<Directory> appDocumentsDir() async {
  if (_docs != null) return _docs!;
  final d = await getApplicationDocumentsDirectory();
  if (!Platform.isWindows) return _docs = d;
  final own = Directory('${d.path}${Platform.pathSeparator}MeetNote');
  await own.create(recursive: true);
  return _docs = own;
}
