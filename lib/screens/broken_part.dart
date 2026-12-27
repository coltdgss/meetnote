import 'package:flutter/widgets.dart';

import '../l10n.dart';

/// Shown in place of a part of a page that failed to build. Flutter's own
/// grey box takes all the room there is, in a list even without end, and so
/// hides everything below it; this takes one or two lines. What went wrong
/// is in the app's log.
///
/// It relies on nothing around it, as anything may be what failed.
Widget brokenPart(FlutterErrorDetails details) {
  String text;
  try {
    text = t('part_broken');
  } catch (_) {
    text = '!';
  }
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        text,
        style: const TextStyle(
          // Readable on light and on dark.
          color: Color(0xFFB3261E),
          backgroundColor: Color(0xFFF9DEDC),
          fontSize: 14,
          fontWeight: FontWeight.w400,
          decoration: TextDecoration.none,
        ),
      ),
    ),
  );
}
