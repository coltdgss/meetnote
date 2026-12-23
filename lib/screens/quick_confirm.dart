import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../projects.dart';
import '../services/confirm.dart';
import '../services/people.dart';
import '../services/pipeline.dart';
import '../services/project_memory.dart';
import '../services/speaker_suggest.dart';
import '../services/voice_engine.dart';
import '../settings.dart';
import '../storage.dart';
import 'widgets.dart' show friendlyError;

/// What came out of the questions; [finished] when none is left.
typedef ConfirmOutcome = ({ConfirmAnswers answers, bool finished});

/// Asks [questions] about [m] one at a time. Each is answered with a tap,
/// which moves on by itself. Closing early keeps what was answered. Null
/// when nothing was answered.
Future<ConfirmOutcome?> showQuickConfirm(
  BuildContext context,
  Meeting m,
  List<ConfirmQuestion> questions, {
  Future<void> Function(Object? time)? play,
  Future<void> Function()? stop,
}) async {
  await PeopleStore.instance.load();
  final all = await MeetingStore.instance.list();
  final memory = await memoryFor(m);
  final ready = await VoiceEngine.instance.ready().catchError((_) => true);
  if (!context.mounted) return null;
  final answers = ConfirmAnswers();
  final finished = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => QuickConfirmSheet(
      meeting: m,
      questions: questions,
      answers: answers,
      others: [
        for (final x in all)
          if (x.id != m.id) x,
      ],
      memory: memory,
      voiceReady: ready,
      play: play,
      stop: stop,
    ),
  );
  final any =
      answers.projectId != null ||
      answers.names.isNotEmpty ||
      answers.words.isNotEmpty ||
      answers.wrongTerms.isNotEmpty ||
      answers.voices.isNotEmpty;
  if (finished != true && !any) return null;
  return (answers: answers, finished: finished == true);
}

class QuickConfirmSheet extends StatefulWidget {
  const QuickConfirmSheet({
    super.key,
    required this.meeting,
    required this.questions,
    required this.answers,
    required this.others,
    required this.memory,
    required this.voiceReady,
    this.play,
    this.stop,
  });

  final Meeting meeting;
  final List<ConfirmQuestion> questions;

  /// Filled in while the user taps.
  final ConfirmAnswers answers;
  final List<Meeting> others;
  final ProjectMemory memory;

  /// Whether the voice model is on this device.
  final bool voiceReady;

  final Future<void> Function(Object? time)? play;
  final Future<void> Function()? stop;

  @override
  State<QuickConfirmSheet> createState() => _QuickConfirmSheetState();
}

class _QuickConfirmSheetState extends State<QuickConfirmSheet> {
  int _at = 0;
  late bool _voiceReady = widget.voiceReady;
  final _typed = TextEditingController();
  bool _typing = false;
  bool _busy = false;
  String? _error;

  /// Voices left ticked on the last page.
  Set<String>? _keep;
  Timer? _advance;

  ConfirmAnswers get _a => widget.answers;
  Meeting get _m => widget.meeting;

  /// The last page: keep the voices of the people just named.
  bool get _onVoices => _at >= widget.questions.length;
  bool get _asksVoices =>
      Settings.instance.voiceMatch &&
      (_voiceReady
          ? voicesToOffer(_m, _a).isNotEmpty
          : _m.speakerNames.isNotEmpty || _a.names.isNotEmpty);
  int get _total => widget.questions.length + (_asksVoices ? 1 : 0);

  @override
  void dispose() {
    _advance?.cancel();
    _typed.dispose();
    super.dispose();
  }

  void _next() {
    if (!mounted) return;
    _advance = null;
    unawaited(widget.stop?.call());
    final last = _at + 1 >= widget.questions.length;
    if (_onVoices || (last && !_asksVoices)) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _at++;
      _typing = false;
      _typed.clear();
    });
  }

  /// Marks the choice, then moves on once the mark was seen.
  void _choose(VoidCallback mark) {
    if (_advance != null) return;
    setState(mark);
    _advance = Timer(const Duration(milliseconds: 300), _next);
  }

  void _back() {
    unawaited(widget.stop?.call());
    setState(() {
      _at--;
      _typing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = _onVoices
        ? _voices(theme)
        : switch (widget.questions[_at]) {
            final ProjectQuestion q => _project(q),
            final SpeakerQuestion q => _speaker(q, theme),
            final WordQuestion q => _word(q, theme),
            final TermsQuestion q => _terms(q),
          };
    return SafeArea(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (_at > 0)
                      IconButton(
                        tooltip: t('confirm_back'),
                        icon: const Icon(Icons.arrow_back),
                        onPressed: _busy ? null : _back,
                      ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value:
                            (_at + 1) / (_total < _at + 1 ? _at + 1 : _total),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${_at + 1}/${_total < _at + 1 ? _at + 1 : _total}'),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(child: SingleChildScrollView(child: page)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(String title, List<Widget> children, {String? hint}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      if (hint != null) ...[
        const SizedBox(height: 4),
        Text(hint, style: Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height: 12),
      ...children,
    ],
  );

  Widget _choice(
    String text, {
    String? detail,
    IconData? icon,
    bool selected = false,
    required VoidCallback onTap,
  }) => Card.outlined(
    margin: const EdgeInsets.only(bottom: 8),
    color: selected ? Theme.of(context).colorScheme.primaryContainer : null,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: icon == null ? null : Icon(icon),
      title: Text(text),
      subtitle: detail == null || detail.isEmpty ? null : Text(detail),
      trailing: selected ? const Icon(Icons.check_circle) : null,
      onTap: onTap,
    ),
  );

  Widget _skip() => Align(
    alignment: Alignment.centerRight,
    child: TextButton(onPressed: _next, child: Text(t('confirm_skip'))),
  );

  Widget _project(ProjectQuestion q) {
    final tree = ProjectStore.instance.tree;
    return _page(t('confirm_project'), hint: t('confirm_project_hint'), [
      for (final id in q.options)
        _choice(
          tree.pathLabel(id),
          icon: Icons.folder_outlined,
          selected: _a.projectId == id,
          onTap: () => _choose(() => _a.projectId = id),
        ),
      _skip(),
    ]);
  }

  Widget _playButton(Object? time) => widget.play == null
      ? const SizedBox.shrink()
      : IconButton.filledTonal(
          tooltip: t('confirm_listen'),
          icon: const Icon(Icons.play_arrow),
          onPressed: () => widget.play!(time),
        );

  String _why(SpeakerSuggestion s) => [
    if (s.voice != null && s.voice! >= voiceSuggestFloor)
      t('sg_voice').replaceAll('{p}', '${(s.voice! * 100).round()}'),
    if (s.aiGuess) t('sg_ai'),
    if (s.invited) t('sg_invited'),
    if (s.use != null)
      t('sg_meetings')
          .replaceAll('{n}', '${s.use!.count}')
          .replaceAll('{d}', '${s.use!.last.day}/${s.use!.last.month}'),
  ].join(' · ');

  Widget _speaker(SpeakerQuestion q, ThemeData theme) {
    final label = q.speaker.label;
    final names = namesFor(
      _m,
      label,
      people: PeopleStore.instance.people,
      others: widget.others,
      memory: widget.memory,
      given: {..._m.speakerNames, ..._a.names},
    ).take(5).toList();
    final given = _a.names[label];
    void name(String n) => _choose(() {
      _a.names[label] = n;
      _keep = null;
    });
    return _page(t('confirm_who'), [
      Card.filled(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: SpeakerAvatar(q.speaker, size: 34),
          title: Text(
            '“${q.sample}”',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: _playButton(q.playAt),
        ),
      ),
      for (final s in names)
        _choice(
          s.name,
          detail: _why(s),
          icon: s.voice != null && s.voice! >= voiceSuggestFloor
              ? Icons.graphic_eq
              : Icons.person_outline,
          selected: given == s.name,
          onTap: () => name(s.name),
        ),
      if (given != null && !names.any((s) => s.name == given))
        _choice(given, selected: true, onTap: () => name(given)),
      if (_typing)
        TextField(
          controller: _typed,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: t('person_name'),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: t('save'),
              icon: const Icon(Icons.check),
              onPressed: () {
                if (_typed.text.trim().isNotEmpty) name(_typed.text.trim());
              },
            ),
          ),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) name(v.trim());
          },
        )
      else
        _choice(
          t('confirm_other'),
          icon: Icons.edit_outlined,
          onTap: () => setState(() => _typing = true),
        ),
      _skip(),
    ]);
  }

  Widget _word(WordQuestion q, ThemeData theme) {
    final given = _a.words[q.heard];
    final line = _m.segments[q.line];
    final at = line.text.indexOf(q.heard);
    return _page(t('confirm_word'), [
      Card.filled(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          title: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: line.text.substring(0, at < 0 ? 0 : at)),
                TextSpan(
                  text: q.heard,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
                TextSpan(
                  text: at < 0
                      ? line.text
                      : line.text.substring(at + q.heard.length),
                ),
              ],
            ),
          ),
          trailing: _playButton(line.start),
        ),
      ),
      _choice(
        q.better,
        detail: t('confirm_word_better'),
        icon: Icons.auto_fix_high,
        selected: given == q.better,
        onTap: () => _choose(() => _a.words[q.heard] = q.better),
      ),
      _choice(
        q.heard,
        detail: t('confirm_word_same'),
        icon: Icons.done,
        selected: given == q.heard,
        onTap: () => _choose(() => _a.words[q.heard] = q.heard),
      ),
      _skip(),
    ]);
  }

  Widget _terms(TermsQuestion q) =>
      _page(t('confirm_terms'), hint: t('confirm_terms_hint'), [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final x in q.terms)
              FilterChip(
                label: Text(x),
                selected: !_a.wrongTerms.contains(x),
                onSelected: (v) => setState(
                  () => v ? _a.wrongTerms.remove(x) : _a.wrongTerms.add(x),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _next, child: Text(t('confirm_right'))),
      ]);

  Future<void> _getModel() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await VoiceEngine.instance.download();
      // The voices of this meeting, so they can be kept right away. Names
      // tapped so far are not in the meeting yet, and stay as they are.
      await recognizeVoices(_m, await MeetingStore.instance.audioPath(_m));
      _voiceReady = true;
    } catch (e) {
      _error = friendlyError('$e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (_voiceReady && voicesToOffer(_m, _a).isEmpty) {
      Navigator.pop(context, true);
    }
  }

  Widget _voices(ThemeData theme) {
    final scheme = theme.colorScheme;
    if (!_voiceReady) {
      return _page(t('confirm_voice'), hint: t('voice_model_missing'), [
        if (_busy)
          ListenableBuilder(
            listenable: VoiceEngine.instance,
            builder: (_, _) => LinearProgressIndicator(
              value: VoiceEngine.instance.downloading,
            ),
          )
        else ...[
          if (_error case final e?)
            Text(e, style: TextStyle(color: scheme.error)),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            onPressed: _getModel,
            label: Text(t('download')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('later')),
          ),
        ],
      ]);
    }
    final labels = voicesToOffer(_m, _a);
    final names = {..._m.speakerNames, ..._a.names};
    final keep = _keep ??= {...labels};
    return _page(
      t('confirm_voice'),
      hint: t('voice_consent_body').replaceAll(
        '{n}',
        [
          for (final l in labels)
            if (keep.contains(l)) names[l]!,
        ].join(', '),
      ),
      [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final l in labels)
              FilterChip(
                label: Text(names[l]!),
                selected: keep.contains(l),
                onSelected: (v) =>
                    setState(() => v ? keep.add(l) : keep.remove(l)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('confirm_voice_ok'),
          icon: const Icon(Icons.fingerprint),
          onPressed: keep.isEmpty
              ? null
              : () {
                  _a.voices.addAll(keep);
                  Navigator.pop(context, true);
                },
          label: Text(t('confirm_voice_ok')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(t('voice_consent_skip')),
        ),
      ],
    );
  }
}
