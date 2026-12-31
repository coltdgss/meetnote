/// What differs between the phone app and the Windows app.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'services/data_folder.dart';

/// Android phones and tablets: foreground service, battery settings,
/// Google sign-in and Android's own audio decoder.
bool get isAndroid => Platform.isAndroid;

/// Windows (and other computers): no notification service or battery
/// settings, and data lives in its own MeetNote folder.
bool get isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Running under `flutter test`.
bool get inFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

Directory? _docs;

/// Where meetings, people and projects are kept. On Android this is the
/// app's private documents folder. On Windows it is Downloads\MeetNote,
/// or the folder the user chose (see services/data_folder.dart); data kept
/// in Documents\MeetNote before is copied there once.
Future<Directory> appDocumentsDir() async {
  if (_docs != null) return _docs!;
  if (!Platform.isWindows) {
    return _docs = await getApplicationDocumentsDirectory();
  }
  return _docs = await resolveDesktopDataDir();
}
