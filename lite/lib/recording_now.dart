import 'package:flutter/foundation.dart';

/// The id of the meeting being recorded right now, or null. Backup waits
/// for it, and ads are never shown while it is set.
final recordingNow = ValueNotifier<String?>(null);
