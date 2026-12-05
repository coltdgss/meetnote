/// MeetNote brand identity: colours, theme, logo mark, watermark and the
/// speaker colours shared by every screen. ©coltdgss
library;

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'models.dart';

class Brand {
  Brand._();

  static const name = 'MeetNote';
  static const owner = 'coltdgss';
  static const watermark = '©$owner';

  /// Indigo: the main brand colour (logo background, buttons).
  static const indigo = Color(0xFF3B47D6);
  static const indigoLight = Color(0xFF4A56E8);
  static const indigoDeep = Color(0xFF232A8C);

  /// Ink: dark text and dark surfaces.
  static const ink = Color(0xFF121735);

  /// The four voice bars of the logo, also the first speaker colours.
  static const teal = Color(0xFF14B8A6);
  static const amber = Color(0xFFF59E0B);
  static const pink = Color(0xFFEC4899);

  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoLight, indigoDeep],
  );

  static ThemeData theme(Brightness b) {
    final dark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: indigo,
      brightness: b,
      primary: dark ? const Color(0xFFB4BBFF) : indigo,
      tertiary: dark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E),
    );
    final radius = BorderRadius.circular(16);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: dark ? const Color(0xFF0D1024) : scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 1,
        backgroundColor: dark ? const Color(0xFF0D1024) : scheme.surface,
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
/// per speaker, on the indigo gradient. Same drawing as branding/*.svg.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32, this.background = true});
  final double size;

  /// false draws only the bubble, for use on an indigo surface.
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
    canvas.drawPath(bubble, Paint()..color = Colors.white);
    const bars = [
      (37.5, 47.0, 11.0, Brand.teal),
      (46.5, 41.0, 23.0, Brand.amber),
      (55.5, 44.0, 17.0, Brand.indigo),
      (64.5, 48.5, 8.0, Brand.pink),
    ];
    for (final (x, y, h, c) in bars) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, 5, h),
          const Radius.circular(2.5),
        ),
        Paint()..color = c,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.background != background;
}

/// Logo and name side by side, for app bars.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const BrandMark(size: 30),
      const SizedBox(width: 10),
      Text(Brand.name, style: Theme.of(context).appBarTheme.titleTextStyle),
    ],
  );
}

/// The quiet ©coltdgss line shown at the bottom of screens.
class Watermark extends StatelessWidget {
  const Watermark({super.key, this.withName = true});
  final bool withName;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Text(
      withName ? '${Brand.name} · ${Brand.watermark}' : Brand.watermark,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: .4,
        color: c.withValues(alpha: .55),
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Speakers
// ---------------------------------------------------------------------------

/// Speaker colours: readable on light surfaces (first) and dark ones (second).
const _speakerColors = [
  (Color(0xFF3B47D6), Color(0xFFA5B4FC)), // indigo
  (Color(0xFF0F8A80), Color(0xFF5EEAD4)), // teal
  (Color(0xFFC2560C), Color(0xFFFDBA74)), // orange
  (Color(0xFFBE2A78), Color(0xFFF9A8D4)), // pink
  (Color(0xFF2F7D32), Color(0xFF86EFAC)), // green
  (Color(0xFF0369A1), Color(0xFF7DD3FC)), // sky
  (Color(0xFF7C3AED), Color(0xFFC4B5FD)), // violet
  (Color(0xFF8D6E07), Color(0xFFFDE68A)), // ochre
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
  });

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

  /// Name to show: confirmed name, else the guess with "?", else "Speaker A".
  String get display =>
      name ?? (guess != null ? '$guess?' : '${t('speaker')} $label');

  /// One or two letters for the avatar.
  String get initials {
    final n = (name ?? guess ?? '').trim();
    if (n.isEmpty) return label;
    final parts = n.split(RegExp(r'\s+'));
    // Japanese and other names without Latin letters: first character.
    if (!RegExp(r'[A-Za-zÀ-ỹ]').hasMatch(n)) return n.characters.first;
    return parts.length == 1
        ? n.characters.first.toUpperCase()
        : (parts.first.characters.first + parts.last.characters.first)
              .toUpperCase();
  }

  Color color(BuildContext context) {
    final c = _speakerColors[index % _speakerColors.length];
    return Theme.of(context).brightness == Brightness.dark ? c.$2 : c.$1;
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
