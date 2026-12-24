import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../models.dart';
import '../services/ask.dart';
import '../services/llm.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'meeting_screen.dart';
import 'report_ai.dart';
import 'widgets.dart';

/// Ask a question across the meetings shown on the home screen (a project,
/// or all of them), answered from their reports with links to each source.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key, required this.meetings, this.scope = ''});

  /// Meetings to ask about, newest first.
  final List<Meeting> meetings;

  /// Name of the project being asked about, or empty for all meetings.
  final String scope;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  final _q = TextEditingController();
  bool _busy = false;
  AskAnswer? _answer;
  String? _error;

  int get _withReports =>
      widget.meetings.where((m) => m.analysis != null).length;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _answer = null;
    });
    try {
      final s = Settings.instance;
      Usage.instance.check(
        free: s.isFree,
        newMeeting: false,
        requests: 1,
        providers: {s.effectiveLlm},
      );
      final a = await askMeetings(
        Analyzer.fromSettings(s),
        q,
        widget.meetings,
        outputLang: s.outputLang,
      );
      if (mounted) setState(() => _answer = a);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Meeting m) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => MeetingScreen(meetingId: m.id)));

  Widget _refs(String title, List<AskRef> refs) {
    if (refs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title),
        for (final r in refs)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(r.text),
            subtitle: Text(
              '${displayTitle(r.meeting)} · ${fmtDate(r.meeting.createdAt)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(r.meeting),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = _withReports.clamp(0, askMaxMeetings);
    final a = _answer;
    return Scaffold(
      appBar: AppBar(title: Text(t('ask_title'))),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              t('ask_scope')
                  .replaceAll('{n}', '$n')
                  .replaceAll(
                    '{scope}',
                    widget.scope.isEmpty ? t('ask_all') : widget.scope,
                  ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _q,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _ask(),
              decoration: InputDecoration(
                hintText: t('ask_hint'),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: t('ask_send'),
                  icon: const Icon(Icons.send),
                  onPressed: n == 0 || _busy ? null : _ask,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (n == 0) Text(t('ask_no_reports')),
            if (_busy) const Center(child: CircularProgressIndicator()),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            if (a != null) ...[
              SelectableText(a.answer, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 12),
              _refs(t('ask_sources'), a.sources),
              _refs(t('ask_open_items'), a.openItems),
              ReportAiButton(place: 'answer', text: () => a.answer),
            ],
          ],
        ),
      ),
    );
  }
}
