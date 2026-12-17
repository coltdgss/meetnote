import 'package:material_ui/material_ui.dart';

import '../ads/ad_banner.dart';
import '../ads/ads.dart';
import '../ads/remove_ads.dart';
import '../i18n.dart';
import '../langs.dart';
import '../models.dart';
import '../settings.dart';
import '../setup.dart';
import '../store.dart';
import '../transcriber.dart';
import 'meeting.dart';
import 'record.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'setup_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Meeting> _meetings = [];
  final Map<String, int> _sizes = {};
  bool _loading = true;
  int _missing = 0;

  @override
  void initState() {
    super.initState();
    _load();
    TranscribeJob.current.addListener(_load);
    // Home shows only after the terms are accepted: now ask about ads.
    Ads.start().then((_) => RemoveAds.i.start()).catchError((_) {});
  }

  @override
  void dispose() {
    TranscribeJob.current.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await Store.i.list();
    _sizes.clear();
    for (final m in list) {
      _sizes[m.id] = Store.i.totalBytes(m);
    }
    if (!mounted) return;
    setState(() {
      _meetings = list;
      _loading = false;
    });
    _checkSetup();
  }

  Future<void> _checkSetup() async {
    if (Settings.setupBannerHidden) return;
    final s = await SetupStatus.check();
    if (mounted) setState(() => _missing = s.missing);
  }

  Widget _banner() {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        leading: const Icon(Icons.rocket_launch_outlined),
        title: Text(t('home.setup_banner', {'n': _missing})),
        subtitle: Text(t('home.setup_banner_sub')),
        onTap: () => _open(const SetupScreen()),
        trailing: IconButton(
          tooltip: t('home.hide'),
          icon: const Icon(Icons.close),
          onPressed: () async {
            await Settings.setSetupBannerHidden(true);
            setState(() => _missing = 0);
          },
        ),
      ),
    );
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // A small ad, never while recording (see lib/ads).
      bottomNavigationBar: const AdBanner(),
      appBar: AppBar(
        title: const Text('MeetNote Lite'),
        actions: [
          IconButton(
            tooltip: t('search.title'),
            icon: const Icon(Icons.search),
            onPressed: () => _open(const SearchScreen()),
          ),
          IconButton(
            tooltip: t('settings.guide'),
            icon: const Icon(Icons.help_outline),
            onPressed: () => _open(const GuideScreen()),
          ),
          IconButton(
            tooltip: t('settings.title'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _open(const SettingsScreen()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.mic),
        label: Text(t('home.record')),
        onPressed: () => _open(const RecordScreen()),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  if (_missing > 0) _banner(),
                  if (_meetings.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(t('home.empty'), textAlign: TextAlign.center),
                    ),
                  for (final m in _meetings) _card(m),
                ],
              ),
            ),
    );
  }

  Widget _card(Meeting m) {
    final when = dateLabel(m.created);
    final status = switch (m.status) {
      'transcribing' => t('home.status_transcribing'),
      'failed' => t('home.status_failed'),
      'recorded' => t('home.status_recorded'),
      _ => m.speakerCount > 0 ? t('home.speakers', {'n': m.speakerCount}) : '',
    };
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: InkWell(
        onTap: () => _open(MeetingScreen(meeting: m)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.name.isEmpty ? t('home.meeting_at', {'when': when}) : m.name,
                textDirection: m.name.isEmpty ? null : textDirOf(m.name),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                [
                  when,
                  clock(m.durationSec),
                  m.languagesUsed.map((l) => langOf(l).name).join(', '),
                  if (m.project.isNotEmpty) m.project,
                  sizeLabel(_sizes[m.id] ?? 0),
                  if (status.isNotEmpty) status,
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (m.firstLine.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  m.firstLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
