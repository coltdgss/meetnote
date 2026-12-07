/// The app's version, kept equal to pubspec.yaml (a test checks it).
const appVersion = '0.2.0';

/// The CI run that built this app (passed with --dart-define), or 0 for a
/// build made by hand. Compared with the build number of the latest
/// release to tell whether a newer app is out.
const appBuild = int.fromEnvironment('MEETNOTE_BUILD');

/// The commit this app was built from, or empty for a build made by hand.
const appCommit = String.fromEnvironment('MEETNOTE_COMMIT');

/// "0.2.0 (build 57 · 1a2b3c4)", shown in Settings → About.
String versionLabel() {
  final parts = [
    if (appBuild > 0) 'build $appBuild',
    if (appCommit.length >= 7) appCommit.substring(0, 7),
  ];
  return parts.isEmpty ? appVersion : '$appVersion (${parts.join(' · ')})';
}
