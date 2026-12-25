import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../languages.dart';
import '../models.dart';
import '../services/http_util.dart';
import '../services/pipeline.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'meeting_lang_picker.dart';

String fmtDate(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// "14:05" in local time.
String fmtClock(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

/// Titles starting with "#" are placeholders until the AI suggests one.
String displayTitle(Meeting m) =>
    m.title.startsWith('#') ? m.title.substring(1).trim() : m.title;

/// Asks for a new meeting name, filled with the current one. Returns null
/// when cancelled, left empty or unchanged.
Future<String?> askMeetingName(BuildContext context, Meeting m) async {
  final c = TextEditingController(text: displayTitle(m));
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t('rename')),
      content: TextField(
        key: const ValueKey('meeting_name'),
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => Navigator.pop(ctx, true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t('save')),
        ),
      ],
    ),
  );
  final name = c.text.trim();
  disposeAfterDialog(c);
  if (ok != true || name.isEmpty || name == m.title) return null;
  return name;
}

/// Translates known error keys, otherwise shows the raw message.
String friendlyError(String? e) {
  if (e == null) return '';
  final reset = nextFreeReset();
  final resetAt =
      '${reset.hour.toString().padLeft(2, '0')}:${reset.minute.toString().padLeft(2, '0')}';
  if (e.contains(dailyQuotaTag) || e.contains('limit_free_day')) {
    return t('limit_free_day').replaceAll('{time}', resetAt);
  }
  for (final k in ['limit_meetings_day', 'limit_budget', 'limit_credit']) {
    if (e.startsWith(k)) {
      return t(k).replaceAll('{x}', e.substring(k.length).trim());
    }
  }
  // A language pack is needed to transcribe on the device: 'pack_wifi|Name'.
  final pack = RegExp(r'(stt_pack_wifi|stt_pack_failed)\|(.+)').firstMatch(e);
  if (pack != null) return t(pack[1]!).replaceAll('{x}', pack[2]!.trim());
  for (final k in [
    'missing_stt_key',
    'missing_llm_key',
    'no_speech',
    'processing_interrupted',
    'interrupted',
  ]) {
    if (e.contains(k)) return t(k);
  }
  final kind = errorKind(e);
  return kind == null ? e : '${t('err_$kind')}\n\n$e';
}

/// The kind of a stored error message, for a plain-language explanation:
/// bad_key, quota, server, network, timeout, too_long, or null.
String? errorKind(String e) {
  if (RegExp(r'\(HTTP 40[13]\)').hasMatch(e)) return 'bad_key';
  // Gemini rejects a wrong key with HTTP 400.
  if (e.contains('API key not valid') || e.contains('API_KEY_INVALID')) {
    return 'bad_key';
  }
  if (e.contains('(HTTP 429)')) return 'quota';
  if (RegExp(r'\(HTTP 5\d\d\)').hasMatch(e)) return 'server';
  // Waited too long for an answer: not a lost connection, and trying the
  // same request again by itself would most likely wait just as long.
  if (e.contains('TimeoutException')) return 'timeout';
  if (RegExp(
    r'SocketException|ClientException|HandshakeException|Failed host lookup|Connection (reset|refused|closed)',
  ).hasMatch(e)) {
    return 'network';
  }
  if (e.contains('cut off') || e.contains('too long')) return 'too_long';
  return null;
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.meeting});
  final Meeting meeting;

  @override
  Widget build(BuildContext context) {
    final running = Pipeline.instance.running[meeting.id];
    final scheme = Theme.of(context).colorScheme;
    if (running != null) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    final (color, icon) = switch (meeting.status) {
      MeetingStatus.done => (scheme.primary, Icons.check_circle),
      MeetingStatus.error => (scheme.error, Icons.error),
      _ => (scheme.outline, Icons.hourglass_empty),
    };
    return Tooltip(
      message: t('status_${meeting.status.name}'),
      child: Icon(icon, color: color),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
          ],
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}

class Bullet extends StatelessWidget {
  const Bullet(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('•  '),
        Expanded(child: SelectableText(text)),
      ],
    ),
  );
}

/// A timestamp chip that seeks the player when tapped.
class TimeChip extends StatelessWidget {
  const TimeChip(this.label, {super.key, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (label.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        avatar: const Icon(Icons.play_arrow, size: 16),
        label: Text(label),
        onPressed: onTap,
      ),
    );
  }
}

/// Disposes a dialog's controller after the dialog's closing animation,
/// which still reads it for a few frames after showDialog returns.
void disposeAfterDialog(ChangeNotifier c) =>
    Future.delayed(const Duration(seconds: 1), c.dispose);

/// Keeps content at a comfortable reading width on tablets, unfolded
/// phones and computer windows; phones in portrait are not changed.
class Readable extends StatelessWidget {
  const Readable({super.key, required this.child, this.maxWidth = 960});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => c.maxWidth <= maxWidth
        ? child
        : Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: maxWidth, child: child),
          ),
  );
}

/// Asks before an action that is hard to undo. True when the user agrees.
Future<bool> confirmAction(
  BuildContext context,
  String message, {
  required String action,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(c).colorScheme.error,
                  foregroundColor: Theme.of(c).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Short name of a spoken language on the quick switch: VI, JA, VI+JA...
String quickLangLabel(String code) =>
    code == 'auto' ? t('lang_auto') : code.toUpperCase();

/// The two languages of a translated meeting: JA ⇄ VI.
String translatePairLabel(String pair) =>
    spokenParts(pair).map(quickLangLabel).join(' ⇄ ');

/// One button, next to the record button, that switches the spoken
/// language between the two or three chosen by the user. All are shown and
/// the one in use is filled, so the language can be read at a glance. With
/// two, a tap anywhere goes to the other; with three, a tap on a language
/// goes to that one.
class QuickLangSwitch extends StatelessWidget {
  const QuickLangSwitch({
    super.key,
    required this.current,
    required this.onChanged,
    this.height = 48,
  });

  /// Language in use (may be none of them, e.g. auto).
  final String current;
  final ValueChanged<String>? onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final scheme = Theme.of(context).colorScheme;
    final shown = [
      if (!s.quickLangs.contains(current)) current,
      ...s.quickLangs,
    ];
    final direct = shown.length > 2;
    final name = meetingLangName(current);
    final onTap = onChanged == null || direct
        ? null
        : () => onChanged!(s.quickNext(current));
    return Semantics(
      button: true,
      label: '${t('meeting_lang')}: $name',
      child: Tooltip(
        message: '${t('meeting_lang')}: $name\n${t('quick_lang_tip')}',
        child: Material(
          color: scheme.surfaceContainerHigh,
          shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final code in shown)
                      _QuickLang(
                        code: code,
                        selected: code == current,
                        onTap: !direct || onChanged == null || code == current
                            ? null
                            : () => onChanged!(code),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One language of [QuickLangSwitch], at least 44 wide so that a finger
/// finds it.
class _QuickLang extends StatelessWidget {
  const _QuickLang({required this.code, required this.selected, this.onTap});
  final String code;
  final bool selected;

  /// Null when a tap is for the whole switch, or changes nothing.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pill = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      alignment: Alignment.center,
      constraints: const BoxConstraints(minWidth: 44),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: selected ? scheme.primary : Colors.transparent,
      ),
      child: Text(
        quickLangLabel(code),
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
    if (onTap == null) return pill;
    return Semantics(
      button: true,
      label: meetingLangName(code),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: ValueKey('quick-$code'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: pill,
      ),
    );
  }
}

/// The spoken language while recording: every choice is one tap, the
/// quick-switch languages, the one the meeting [started] in, and a mix of
/// languages ([Settings.mixFor]). The last button opens all the others.
class LiveLangSwitch extends StatelessWidget {
  const LiveLangSwitch({
    super.key,
    required this.current,
    required this.started,
    required this.onChanged,
    required this.onMore,
    this.height = 48,
  });

  /// Language in use.
  final String current;
  final String started;

  /// Null while it cannot be changed.
  final ValueChanged<String>? onChanged;
  final VoidCallback? onMore;
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = Settings.instance;
    final scheme = Theme.of(context).colorScheme;
    final all = {...s.quickLangs, started, current, s.mixFor(current)};
    final shown = [...all.where((c) => !isMixLang(c)), ...all.where(isMixLang)];
    Widget part({
      required Key key,
      required String label,
      required VoidCallback? onTap,
      required Widget child,
      bool? selected,
    }) => Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: label,
        child: InkWell(
          key: key,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            alignment: Alignment.center,
            constraints: const BoxConstraints(minWidth: 48),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected == true ? scheme.primary : Colors.transparent,
            ),
            child: child,
          ),
        ),
      ),
    );
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final code in shown)
              part(
                key: ValueKey('live-lang-$code'),
                label: '${t('meeting_lang')}: ${meetingLangName(code)}',
                selected: code == current,
                onTap: onChanged == null ? null : () => onChanged!(code),
                child: Text(
                  quickLangLabel(code),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: code == current
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            part(
              key: const ValueKey('live-lang-more'),
              label: t('lang_other'),
              onTap: onMore,
              child: Icon(
                Icons.expand_more,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A row that scrolls sideways can also be dragged with the mouse: without
/// a touch screen its last items could not be reached otherwise.
class DragRow extends StatelessWidget {
  const DragRow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context)
        .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
    child: child,
  );
}

/// A button bar at the bottom of a page, as wide as the page's [Readable]
/// column.
class BottomActions extends StatelessWidget {
  const BottomActions({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: child,
      ),
    ),
  );
}
