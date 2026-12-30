/// Which edition of the app this is.
///
/// "full" is the build published on GitHub (APK and Windows installer).
/// "play" is the Google Play build (`flutter build appbundle --flavor play`):
/// no offline dictionary, no update check against GitHub (Play updates the
/// app itself, and its policy forbids apps that update themselves), and no
/// direct "ignore battery optimisation" request (Play limits that
/// permission, so the app opens the system settings page instead).
library;

import 'package:flutter/services.dart' show appFlavor;

/// True in the Google Play build. `--dart-define=MEETNOTE_PLAY=true` turns it
/// on in tests and in builds that have no Android flavor.
const bool isPlayEdition =
    appFlavor == 'play' || bool.fromEnvironment('MEETNOTE_PLAY');

/// Whether the device tells the speakers of one meeting apart (Speaker A, B,
/// C) after the meeting. What describes a voice is only in memory while it
/// works; nobody is recognised.
const bool speakersApartAllowed =
    !isPlayEdition || bool.fromEnvironment('MEETNOTE_PLAY_SPEAKERS');
