import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/mic_watch.dart';
import 'widgets.dart';

/// How to record a phone call or an online meeting (Zalo, Zoom, Meet,
/// Lark, Teams...) on Android: the "record during calls" helper, the
/// loudspeaker, each app's own recording, and what Android blocks.
class CallGuideScreen extends StatefulWidget {
  const CallGuideScreen({super.key});

  @override
  State<CallGuideScreen> createState() => _CallGuideScreenState();
}

class _CallGuideScreenState extends State<CallGuideScreen>
    with WidgetsBindingObserver {
  bool? _on;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from Android's Accessibility settings: show the new state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final on = await MicPlatform.callHelperEnabled();
    if (mounted) setState(() => _on = on);
  }

  Future<void> _open() async {
    if (await MicPlatform.openCallHelper() || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('call_helper_failed'))));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = _on;
    Widget section(String key) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t('${key}_t'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(t('${key}_b')),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(t('call_rec'))),
      body: Readable(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (!isPlayEdition)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: on == true
                      ? scheme.primaryContainer
                      : scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          on == true
                              ? Icons.phone_in_talk
                              : Icons.phone_disabled,
                          color: on == true
                              ? scheme.onPrimaryContainer
                              : scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            on == null
                                ? '…'
                                : t(on ? 'call_helper_on' : 'call_helper_off'),
                            style: TextStyle(
                              color: on == true
                                  ? scheme.onPrimaryContainer
                                  : scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: on == true
                          ? TextButton(
                              onPressed: _open,
                              child: Text(t('call_helper_open')),
                            )
                          : FilledButton.icon(
                              key: const ValueKey('call_helper_enable'),
                              onPressed: _open,
                              icon: const Icon(Icons.phone_in_talk),
                              label: Text(t('call_helper_enable')),
                            ),
                    ),
                  ],
                ),
              ),
            if (!isPlayEdition) ...[
              section('call_guide_how'),
              section('call_guide_setup'),
            ],
            section('call_guide_during'),
            section('call_guide_apps'),
            section('call_guide_limits'),
          ],
        ),
      ),
    );
  }
}
