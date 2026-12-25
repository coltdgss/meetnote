import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../langs.dart';
import '../models.dart';
import '../playback.dart';
import '../search.dart';
import '../store.dart';
import '../widgets/player_bar.dart';
import 'meeting.dart';

/// Finds words across meetings, all of them or one project's. Tapping a
/// line plays the recording from there.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.project});

  /// Start with this project chosen; null for all meetings.
  final String? project;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  String? _project;
  List<String> _projects = [];
  List<SearchHit>? _hits;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _project = widget.project;
    Store.i.list().then((ms) {
      if (!mounted) return;
      setState(() {
        _projects = {for (final m in ms) if (m.project.trim().isNotEmpty) m.project.trim()}
            .toList()
          ..sort();
      });
    });
  }

  @override
  void dispose() {
    _q.dispose();
    LinePlayer.i.stop();
    super.dispose();
  }

  Future<void> _search() async {
    if (_q.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final hits = await searchMeetings(_q.text, project: _project);
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    return Scaffold(
      appBar: AppBar(title: Text(t('search.title'))),
      bottomNavigationBar: const PlayerBar(),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: t('search.hint'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: t('search.go'),
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: _search,
                ),
              ),
            ),
          ),
          if (_projects.isNotEmpty)
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                children: [
                  for (final p in [null, ..._projects])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: Text(p ?? t('search.all_projects')),
                        selected: _project == p,
                        onSelected: (_) {
                          setState(() => _project = p);
                          if (_q.text.trim().isNotEmpty) _search();
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: hits == null
                ? Center(child: Text(t('search.tip'), textAlign: TextAlign.center))
                : hits.isEmpty
                    ? Center(child: Text(t('search.none', {'q': _q.text.trim()})))
                    : _results(hits),
          ),
        ],
      ),
    );
  }

  Widget _results(List<SearchHit> hits) {
    final theme = Theme.of(context);
    final q = _q.text.trim();
    return ListView.builder(
      itemCount: hits.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(t('search.count', {'n': hits.length}), style: theme.textTheme.bodySmall),
          );
        }
        final h = hits[i - 1];
        final first = i == 1 || hits[i - 2].meeting != h.meeting;
        final text = h.segment.text;
        final end = (h.at + q.length).clamp(h.at, text.length);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (first)
              ListTile(
                dense: true,
                title: Text(h.meeting.name, style: theme.textTheme.titleSmall),
                subtitle: Text([
                  if (h.meeting.project.isNotEmpty) h.meeting.project,
                  dateLabel(h.meeting.created),
                ].join(' · ')),
                trailing: IconButton(
                  tooltip: t('search.open'),
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => MeetingScreen(meeting: h.meeting)),
                  ),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: Text.rich(
                TextSpan(children: [
                  TextSpan(text: text.substring(0, h.at)),
                  TextSpan(
                    text: text.substring(h.at, end),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      backgroundColor: theme.colorScheme.secondaryContainer,
                    ),
                  ),
                  TextSpan(text: text.substring(end)),
                ]),
                textDirection: textDirOf(text),
              ),
              subtitle: Text(clock(h.segment.start)),
              onTap: () => LinePlayer.i.playFrom(h.meeting, h.segment.start),
            ),
          ],
        );
      },
    );
  }
}
