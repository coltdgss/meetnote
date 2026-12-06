import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../l10n.dart';
import '../models.dart';
import '../services/people.dart';
import '../settings.dart';
import '../storage.dart';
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
  final _hooked = <TextEditingController>{};

  @override
  void initState() {
    super.initState();
    PeopleStore.instance.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    for (final c in _names.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _options {
    final seen = <String>{};
    return [
      for (final n in [
        for (final p in PeopleStore.instance.people) p.name,
        ...Settings.instance.knownPeople,
      ])
        if (n.trim().isNotEmpty && seen.add(n.trim().toLowerCase())) n.trim(),
    ];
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
    for (final label in _saveVoice) {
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
                      Autocomplete<String>(
                        initialValue: _names[s.label]!.value,
                        optionsBuilder: (v) {
                          final q = v.text.trim().toLowerCase();
                          return _options.where(
                            (o) => q.isEmpty || o.toLowerCase().contains(q),
                          );
                        },
                        onSelected: (v) => _names[s.label]!.text = v,
                        fieldViewBuilder: (context, c, focus, onSubmit) {
                          if (_hooked.add(c)) {
                            c.addListener(() => _names[s.label]!.text = c.text);
                          }
                          return TextField(
                            controller: c,
                            focusNode: focus,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              labelText: t('person_name'),
                              isDense: true,
                              prefixIcon: const Icon(Icons.person_outline),
                            ),
                          );
                        },
                      ),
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
