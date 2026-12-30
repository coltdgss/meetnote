/// MeetNote brand identity: colours, theme, logo mark, watermark and the
/// speaker colours shared by every screen. ©coltdgss
library;

import 'package:material_ui/material_ui.dart';

import 'edition.dart';
import 'l10n.dart';
import 'models.dart';
import 'platform.dart';

class Brand {
  Brand._();

  /// The commercial edition carries the company's name and contact; the
  /// full edition its author's.
  static const name = isPlayEdition ? 'Meet Note' : 'MeetNote';
  static const owner = isPlayEdition ? 'G-SS CO.,LTD' : 'coltdgss';

  /// The owner's web app, linked from the foot of every report.
  static const site = 'wtemple.app';
  static const siteUrl = 'https://$site';
  static const watermark = '©$owner';

  /// Developer credit shown under the watermark.
  static const developer = 'Nguyễn Văn Trung';
  static const developerEmail = 'decode9.0525@gmail.com';
  static String get credit => isPlayEdition
      ? supportEmail
      : '${t('dev_by').replaceAll('{x}', developer)} / Email: $developerEmail';

  /// The one public address for every G-SS Labs app.
  static const supportEmail = 'info@wtemple.app';

  // The main brand colours follow the owner's feng shui (Canh Ngọ 1990,
  // Lộ Bàng Thổ): Hỏa colours (purple, red, orange) feed Thổ, and Thổ
  // colours (gold, earth brown) match it. Functional colours (speakers,
  // status, warnings) are chosen for clarity and may use any hue.

  /// Plum: the main brand colour (buttons, links).
  static const plum = Color(0xFF7E2A8E);

  /// Logo gradient: purple into fire red.
  static const gradientStart = Color(0xFF8A2E9E);
  static const gradientEnd = crimson;

  /// Ink: dark text and dark surfaces, a warm plum-brown.
  static const ink = Color(0xFF2A1630);

  /// Gold: also marks a starred person.
  static const gold = Color(0xFFE0A100);

  /// The red of the logo. The commercial edition's is the G-SS red.
  static const crimson = isPlayEdition ? Color(0xFFCD2424) : Color(0xFFC8323A);

  /// The four voice bars of the logo, left to right. The commercial edition
  /// has the colours of the G-SS logo: yellow, blue, red and green (Owner,
  /// 24/12/2026).
  static const bars = isPlayEdition
      ? [Color(0xFFF2B600), Color(0xFF2F86C6), crimson, Color(0xFF3A9147)]
      : [gold, Color(0xFFEA580C), crimson, Color(0xFF8A5A2B)];

  /// Speech bubble: warm cream rather than cold white.
  static const cream = Color(0xFFFFF8EC);

  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gradientStart, gradientEnd],
  );

  static ThemeData theme(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: plum,
      brightness: b,
      primary: dark ? const Color(0xFFE2B6EE) : plum,
      tertiary: dark ? const Color(0xFFF5C451) : const Color(0xFF8A5A00),
    );
    final radius = BorderRadius.circular(16);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: dark ? const Color(0xFF160E1A) : scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 1,
        backgroundColor: dark ? const Color(0xFF160E1A) : scheme.surface,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .5)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      // In a wide window a message across the whole bottom edge would cover
      // the page: there it is a small card above the bottom bar.
      snackBarTheme: isDesktop
          ? const SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              width: 480,
            )
          : null,
      tabBarTheme: TabBarThemeData(
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        dividerColor: scheme.outlineVariant.withValues(alpha: .5),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: .5),
      ),
    );
  }
}

/// The MeetNote logo: a speech bubble holding four voice bars, one colour
/// per speaker, on the purple-to-red gradient. Same drawing as branding/*.svg
/// (branding/play for the commercial edition).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32, this.background = true});
  final double size;

  /// false draws only the bubble, for use on a brand-coloured surface.
  final bool background;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(background)),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.background);
  final bool background;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on the 108-unit adaptive icon grid.
    canvas.scale(size.width / 108);
    if (background) {
      final r = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 108, 108),
        const Radius.circular(26),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..shader = Brand.gradient.createShader(
            const Rect.fromLTWH(0, 0, 108, 108),
          ),
      );
      // Same enlargement as the launcher icon.
      canvas.translate(-4.86, -4.86);
      canvas.scale(1.09);
    }
    final bubble = Path()
      ..moveTo(38, 33)
      ..lineTo(70, 33)
      ..arcToPoint(const Offset(82, 45), radius: const Radius.circular(12))
      ..lineTo(82, 60)
      ..arcToPoint(const Offset(70, 72), radius: const Radius.circular(12))
      ..lineTo(48, 72)
      ..lineTo(37, 81)
      ..lineTo(37, 71.4)
      ..arcToPoint(const Offset(26, 60), radius: const Radius.circular(12))
      ..lineTo(26, 45)
      ..arcToPoint(const Offset(38, 33), radius: const Radius.circular(12))
      ..close();
    canvas.drawPath(bubble, Paint()..color = Brand.cream);
    const bars = [
      (37.5, 47.0, 11.0),
      (46.5, 41.0, 23.0),
      (55.5, 44.0, 17.0),
      (64.5, 48.5, 8.0),
    ];
    for (final (i, (x, y, h)) in bars.indexed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, 5, h),
          const Radius.circular(2.5),
        ),
        Paint()..color = Brand.bars[i],
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.background != background;
}

/// Logo and name side by side, for app bars.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  // Narrow phones with many app bar buttons: smaller, never a cut name.
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const BrandMark(size: 30),
        const SizedBox(width: 10),
        Text(
          Brand.name,
          maxLines: 1,
          softWrap: false,
          style: Theme.of(context).appBarTheme.titleTextStyle,
        ),
      ],
    ),
  );
}

/// The quiet ©coltdgss line, plus the developer credit, shown at the bottom
/// of screens.
class Watermark extends StatelessWidget {
  const Watermark({super.key, this.withName = true});
  final bool withName;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          withName ? '${Brand.name} · ${Brand.watermark}' : Brand.watermark,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: .4,
            color: c.withValues(alpha: .55),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          Brand.credit,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: c.withValues(alpha: .5)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Speakers
// ---------------------------------------------------------------------------

/// Speaker colours: readable on light surfaces (first) and dark ones (second).
const _speakerColors = [
  // Functional colours: picked to tell voices apart, not for feng shui
  // (only the main brand colour follows it). The first is the brand plum.
  (Color(0xFF7E2A8E), Color(0xFFE2B6EE)), // plum
  (Color(0xFF0F8A80), Color(0xFF5EEAD4)), // teal
  (Color(0xFFC2560C), Color(0xFFFDBA74)), // orange
  (Color(0xFF0369A1), Color(0xFF7DD3FC)), // blue
  (Color(0xFFBE2A78), Color(0xFFF9A8D4)), // pink
  (Color(0xFF2F7D32), Color(0xFF86EFAC)), // green
  (Color(0xFF8D6E07), Color(0xFFFDE68A)), // ochre
  (Color(0xFF55607A), Color(0xFFCBD5E1)), // slate
];

/// Who spoke in a meeting, how long, and in which colour.
class SpeakerInfo {
  SpeakerInfo({
    required this.label,
    required this.index,
    required this.seconds,
    required this.lines,
    this.name,
    this.guess,
    this.voiceScore,
    this.side,
  });

  /// Where the speaker was heard when the microphone and the device's sound
  /// were both recorded: me, room or remote (see Meeting.speakerSide).
  final String? side;

  /// Raw label from speech recognition (A, B, C...).
  final String label;

  /// Order of first appearance; picks the colour.
  final int index;
  final double seconds;
  final int lines;

  /// Name the user confirmed.
  final String? name;

  /// Name the AI guessed from the transcript, not yet confirmed.
  final String? guess;

  /// Voice similarity (0-1) when the name came from a saved voice.
  final double? voiceScore;

  /// Name to show: confirmed name, else the guess with "?", else "Speaker A".
  /// Without either, the side tells "you" from the people in the call.
  String get display =>
      name ??
      (guess != null
          ? '$guess?'
          : switch (side) {
              'me' => t('speaker_me'),
              'remote' => '${t('speaker')} $label (${t('side_remote')})',
              'room' => '${t('speaker')} $label (${t('side_room')})',
              _ => '${t('speaker')} $label',
            });

  /// One or two letters for the avatar.
  String get initials => initialsOf(name ?? guess ?? '', fallback: label);

  /// How the name was found: user, voice, ai, or null if unknown.
  String? get source => voiceScore != null
      ? 'voice'
      : name != null
      ? 'user'
      : guess != null
      ? 'ai'
      : null;

  Color color(BuildContext context) {
    final c = _speakerColors[index % _speakerColors.length];
    return Theme.of(context).brightness == Brightness.dark ? c.$2 : c.$1;
  }
}

/// One or two letters for an avatar: first letters of the first and last
/// word for Latin names, the first character otherwise.
String initialsOf(String n, {String fallback = '?'}) {
  final letter = RegExp(r'\p{L}', unicode: true);
  final words = [
    for (final w in n.trim().split(RegExp(r'\s+')))
      if (letter.firstMatch(w) case final m?) m.group(0)!,
  ];
  if (words.isEmpty) return fallback;
  // Japanese, Chinese and other names without Latin letters: first character.
  if (!RegExp(r'[A-Za-zÀ-ỹ]').hasMatch(words.first)) return words.first;
  return (words.length == 1 ? words.first : words.first + words.last)
      .toUpperCase();
}

/// A saved person's avatar, coloured by their id so it stays the same.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.id,
    required this.name,
    this.size = 40,
  });
  final String id;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = _speakerColors[id.hashCode.abs() % _speakerColors.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dark ? c.$2 : c.$1,
        shape: BoxShape.circle,
      ),
      child: Text(
        initialsOf(name),
        style: TextStyle(
          fontSize: size * .4,
          height: 1,
          fontWeight: FontWeight.w700,
          color: dark ? Brand.ink : Colors.white,
        ),
      ),
    );
  }
}

/// The speakers of a meeting in order of first appearance.
List<SpeakerInfo> meetingSpeakers(Meeting m) {
  final order = <String>[];
  final secs = <String, double>{};
  final lines = <String, int>{};
  for (final s in m.segments) {
    if (!secs.containsKey(s.speaker)) order.add(s.speaker);
    secs[s.speaker] = (secs[s.speaker] ?? 0) + (s.end - s.start).clamp(0, 1e9);
    lines[s.speaker] = (lines[s.speaker] ?? 0) + 1;
  }
  return [
    for (var i = 0; i < order.length; i++)
      SpeakerInfo(
        label: order[i],
        index: i,
        seconds: secs[order[i]]!,
        lines: lines[order[i]]!,
        name: m.speakerNames[order[i]],
        guess: m.speakerGuesses[order[i]],
        voiceScore: m.speakerVoice[order[i]]?.score,
        side: m.speakerSide[order[i]],
      ),
  ];
}

/// Finds the speaker an AI text field (a name or a label) refers to.
SpeakerInfo? speakerFor(List<SpeakerInfo> speakers, String text) {
  final q = text.trim().toLowerCase();
  if (q.isEmpty) return null;
  for (final s in speakers) {
    for (final v in [s.name, s.guess, s.label, '${t('speaker')} ${s.label}']) {
      if (v != null && v.trim().toLowerCase() == q) return s;
    }
  }
  return null;
}

/// A round avatar with the speaker's initials in their colour.
class SpeakerAvatar extends StatelessWidget {
  const SpeakerAvatar(this.speaker, {super.key, this.size = 28});
  final SpeakerInfo speaker;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = speaker.color(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final unsure = speaker.name == null;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: unsure
            ? Color.alphaBlend(
                c.withValues(alpha: .16),
                Theme.of(context).colorScheme.surface,
              )
            : c,
        shape: BoxShape.circle,
        border: unsure ? Border.all(color: c, width: 1.5) : null,
      ),
      child: Text(
        speaker.initials,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * .42,
          height: 1,
          fontWeight: FontWeight.w700,
          color: unsure ? c : (dark ? Brand.ink : Colors.white),
        ),
      ),
    );
  }
}

/// A speaker's avatar and name, for analysis cards.
class SpeakerTag extends StatelessWidget {
  const SpeakerTag({super.key, required this.speakers, required this.text});
  final List<SpeakerInfo> speakers;
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = speakerFor(speakers, text);
    final style = Theme.of(context).textTheme.labelLarge;
    if (s == null) return Text(text, style: style);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SpeakerAvatar(s, size: 22),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            s.display,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(color: s.color(context)),
          ),
        ),
      ],
    );
  }
}
