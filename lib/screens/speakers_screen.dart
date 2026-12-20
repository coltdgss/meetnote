import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/people.dart';
import '../services/speaker_suggest.dart';
import '../settings.dart';
import '../storage.dart';
import 'consent_check.dart';
import 'people_screen.dart';
import 'widgets.dart';

/// Name the speakers of a meeting: pick a saved person or type a new name,
/// and save the voice to that person's profile so it is recognised next time.
/// Returns true when something changed.
Future<bool?> editSpeakers(
  BuildContext context,
  Meeting m, {
  void Function(double)? play,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => SpeakersScreen(meeting: m, play: play),
  ),
);

class SpeakersScreen extends StatefulWidget {
  const SpeakersScreen({super.key, required this.meeting, this.play});
  final Meeting meeting;
  final void Function(double)? play;

  @override
  State<SpeakersScreen> createState() => _SpeakersScreenState();
}

class _SpeakersScreenState extends State<SpeakersScreen> {
  late final List<SpeakerInfo> _speakers = meetingSpeakers(widget.meeting);
  late final Map<String, TextEditingController> _names = {
    for (final s in _speakers)
      s.label: TextEditingController(text: s.name ?? s.guess ?? ''),
  };

  /// Labels whose voice is saved to the chosen person on save.
  late final Set<String> _saveVoice = {
    for (final s in _speakers)
      if (widget.meeting.speakerPrints.containsKey(s.label) &&
          s.source != 'voice')
        s.label,
  };
  bool _saving = false;
  late final Map<String, FocusNode> _focus = {
    for (final s in _speakers) s.label: FocusNode(),
  };

  /// How often and when each name was used in other meetings.
  Map<String, NameUse> _uses = const {};

  @override
  void initState() {
    super.initState();
    for (final c in _names.values) {
      c.addListener(_typed);
    }
    PeopleStore.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    MeetingStore.instance.list().then((all) {
      if (!mounted) return;
      setState(() => _uses = nameUses(all, exceptId: widget.meeting.id));
    }, onError: (_) {});
  }

  void _typed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in _names.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Saved people for speaker [label], best match first.
  List<SpeakerSuggestion> _suggest(String label, String query) =>
      suggestSpeakers(
        m: widget.meeting,
        label: label,
        people: PeopleStore.instance.people,
        knownNames: Settings.instance.knownPeople,
        uses: _uses,
        invited: invitedNames(widget.meeting),
        taken: {
          for (final e in _names.entries)
            if (e.key != label && e.value.text.trim().isNotEmpty)
              e.value.text.trim(),
        },
        query: query,
      );

  /// Why a person is suggested, in a few words.
  String _why(SpeakerSuggestion s) {
    final parts = <String>[
      if (s.voice != null && s.voice! >= voiceSuggestFloor)
        t('sg_voice').replaceAll('{p}', '${(s.voice! * 100).round()}'),
      if (s.aiGuess) t('sg_ai'),
      if (s.invited) t('sg_invited'),
      if (s.use != null)
        t('sg_meetings')
            .replaceAll('{n}', '${s.use!.count}')
            .replaceAll('{d}', '${s.use!.last.day}/${s.use!.last.month}'),
      if (s.usedHere) t('sg_used_here'),
    ];
    if (parts.isEmpty && s.person != null) parts.add(t('sg_saved'));
    return parts.join(' · ');
  }

  Widget _suggestionChips(SpeakerInfo sp) {
    final current = _names[sp.label]!.text.trim().toLowerCase();
    final top = [
      for (final s in _suggest(sp.label, ''))
        if (!s.usedHere && s.score > 0 && s.name.toLowerCase() != current) s,
    ].take(3).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(t('sg_suggested'), style: Theme.of(context).textTheme.bodySmall),
          for (final s in top)
            ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                s.voice != null && s.voice! >= voiceSuggestFloor
                    ? Icons.graphic_eq
                    : s.invited
                    ? Icons.event_outlined
                    : s.aiGuess
                    ? Icons.auto_awesome
                    : Icons.history,
                size: 16,
              ),
              label: Text(
                s.voice != null && s.voice! >= voiceSuggestFloor
                    ? '${s.name} ${(s.voice! * 100).round()}%'
                    : s.name,
              ),
              tooltip: _why(s),
              onPressed: () {
                final c = _names[sp.label]!;
                c.value = TextEditingValue(
                  text: s.name,
                  selection: TextSelection.collapsed(offset: s.name.length),
                );
                _focus[sp.label]!.unfocus();
              },
            ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final m = widget.meeting;
    final names = {
      for (final e in _names.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
    // Two labels with the same name are one person split by mistake:
    // keep the first label and move the other's lines to it.
    final keep = <String, String>{};
    for (final s in _speakers) {
      final n = names[s.label]?.toLowerCase();
      if (n == null) continue;
      final first = keep.putIfAbsent(n, () => s.label);
      if (first != s.label) {
        m.segments = [
          for (final x in m.segments)
            x.speaker == s.label ? x.withSpeaker(first) : x,
        ];
        names.remove(s.label);
        m.speakerVoice.remove(s.label);
        m.speakerGuesses.remove(s.label);
        // A missing print of the kept label can come from the merged one.
        final print = m.speakerPrints.remove(s.label);
        if (print != null) m.speakerPrints.putIfAbsent(first, () => print);
        if (_saveVoice.contains(s.label)) _saveVoice.add(first);
      }
    }
    final store = PeopleStore.instance;
    await store.load();
    for (final e in names.entries) {
      // A name the user changed is no longer a voice match.
      final v = m.speakerVoice[e.key];
      if (v != null && store.byId(v.personId)?.name != e.value) {
        m.speakerVoice.remove(e.key);
      }
    }
    for (final label in m.speakerVoice.keys.toList()) {
      if (!names.containsKey(label)) m.speakerVoice.remove(label);
    }
    m.speakerNames = names;
    var updated = false;
    // A voice print is biometric data: kept only with the person's
    // agreement, which the user confirms here.
    final toSave = [
      for (final label in _saveVoice)
        if (names[label] != null && m.speakerPrints[label] != null) label,
    ];
    if (toSave.isNotEmpty &&
        mounted &&
        !await confirmVoiceConsent(context, [
          for (final l in toSave) names[l]!,
        ])) {
      toSave.clear();
    }
    for (final label in toSave) {
      final name = names[label];
      final print = m.speakerPrints[label];
      if (name == null || print == null) continue;
      final p = await store.findOrAdd(name);
      await store.addPrint(
        p,
        VoicePrint(
          embedding: print,
          source: 'meeting',
          createdAt: DateTime.now(),
          note: displayTitle(m),
        ),
      );
      updated = true;
    }
    await MeetingStore.instance.save(m);
    if (Settings.instance.autoGlossary) {
      await Settings.instance.learnPeople(names.values);
    }
    if (!mounted) return;
    if (updated) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('voice_updated'))));
    }
    Navigator.of(context).pop(true);
  }

  String _sourceText(SpeakerInfo s) => switch (s.source) {
    'voice' => t(
      'by_voice',
    ).replaceAll('{p}', '${((s.voiceScore ?? 0) * 100).round()}'),
    'user' => t('by_user'),
    'ai' => t('by_ai'),
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final m = widget.meeting;
    final total = _speakers.fold<double>(0, (a, s) => a + s.seconds);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(t('speakers_title')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(t('save')),
            ),
          ),
        ],
      ),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(t('speakers_hint'), style: muted),
            ),
            for (final s in _speakers)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SpeakerAvatar(s, size: 34),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${t('speaker')} ${s.label}'
                                  '${total > 0 ? ' · ${(s.seconds * 100 / total).round()}%' : ''}',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: s.color(context),
                                  ),
                                ),
                                if (s.source != null)
                                  Row(
                                    children: [
                                      Icon(
                                        switch (s.source) {
                                          'voice' => Icons.graphic_eq,
                                          'ai' => Icons.auto_awesome,
                                          _ => Icons.check,
                                        },
                                        size: 13,
                                        color: muted?.color,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(_sourceText(s), style: muted),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          if (widget.play != null)
                            IconButton(
                              tooltip: t('play_from_here'),
                              icon: const Icon(Icons.play_circle_outline),
                              onPressed: () => widget.play!(_longestLine(m, s)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      RawAutocomplete<SpeakerSuggestion>(
                        textEditingController: _names[s.label]!,
                        focusNode: _focus[s.label]!,
                        displayStringForOption: (o) => o.name,
                        optionsBuilder: (v) {
                          final typed = v.text.trim();
                          final list = _suggest(s.label, typed);
                          // The name already in the field needs no menu.
                          if (list.length == 1 &&
                              list.first.name.toLowerCase() ==
                                  typed.toLowerCase()) {
                            return const [];
                          }
                          return list.take(12);
                        },
                        optionsViewBuilder: (context, onSelected, options) =>
                            _SuggestionMenu(
                              options: options.toList(),
                              onSelected: onSelected,
                              why: _why,
                            ),
                        fieldViewBuilder: (context, c, focus, onSubmit) =>
                            TextField(
                              controller: c,
                              focusNode: focus,
                              textCapitalization: TextCapitalization.words,
                              onSubmitted: (_) => onSubmit(),
                              decoration: InputDecoration(
                                labelText: t('person_name'),
                                isDense: true,
                                prefixIcon: const Icon(Icons.person_outline),
                              ),
                            ),
                      ),
                      _suggestionChips(s),
                      if (m.speakerPrints.containsKey(s.label))
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _saveVoice.contains(s.label),
                          title: Text(t('save_voice_to_profile')),
                          onChanged: (v) => setState(
                            () => v == true
                                ? _saveVoice.add(s.label)
                                : _saveVoice.remove(s.label),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                icon: const Icon(Icons.groups_outlined),
                label: Text(t('manage_people')),
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const PeopleScreen())),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Start of the speaker's longest line, to hear what they sound like.
  static double _longestLine(Meeting m, SpeakerInfo s) {
    var best = m.segments.firstWhere((x) => x.speaker == s.label);
    for (final x in m.segments) {
      if (x.speaker == s.label && x.end - x.start > best.end - best.start) {
        best = x;
      }
    }
    return best.start;
  }
}

/// The drop-down list under a name field: each saved person with why they
/// are suggested, the best match on top.
class _SuggestionMenu extends StatelessWidget {
  const _SuggestionMenu({
    required this.options,
    required this.onSelected,
    required this.why,
  });
  final List<SpeakerSuggestion> options;
  final void Function(SpeakerSuggestion) onSelected;
  final String Function(SpeakerSuggestion) why;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280, maxWidth: 420),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, i) {
              final o = options[i];
              final text = why(o);
              final best = i == 0 && o.strong && !o.usedHere;
              return ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: best
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  child: Text(
                    o.name.characters.first.toUpperCase(),
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                title: Text(
                  o.name,
                  style: best
                      ? const TextStyle(fontWeight: FontWeight.w600)
                      : null,
                ),
                subtitle: text.isEmpty ? null : Text(text),
                trailing: best
                    ? Icon(
                        Icons.star,
                        size: 16,
                        color: theme.colorScheme.primary,
                      )
                    : null,
                onTap: () => onSelected(o),
              );
            },
          ),
        ),
      ),
    );
  }
}
