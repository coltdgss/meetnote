import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../legal.dart';
import '../widgets/md.dart';

/// Shown once (and again when the texts change) before the app is used.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onAccepted});
  final VoidCallback onAccepted;
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _agree = false;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    Widget point(IconData i, String s) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Icon(i), const SizedBox(width: 12), Expanded(child: Text(s))],
          ),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('MeetNote Lite', style: tt.headlineMedium),
            const SizedBox(height: 4),
            Text(t('welcome.tagline')),
            const SizedBox(height: 24),
            point(Icons.phone_android, noticeOnDevice),
            point(Icons.record_voice_over, noticeRecordingConsent),
            point(Icons.fact_check_outlined, noticeAccuracy),
            point(Icons.send_outlined, noticeSendOut),
            point(Icons.query_stats, noticeStats),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => openLegalDoc(context, 'privacy'),
                  child: Text(t('legal.privacy')),
                ),
                TextButton(
                  onPressed: () => openLegalDoc(context, 'terms'),
                  child: Text(t('legal.terms')),
                ),
              ],
            ),
            CheckboxListTile(
              value: _agree,
              onChanged: (v) => setState(() => _agree = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(t('welcome.agree')),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _agree
                  ? () async {
                      await Legal.accept();
                      widget.onAccepted();
                    }
                  : null,
              child: Text(t('welcome.start')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the privacy policy or terms ([doc] is 'privacy' or 'terms') in the
/// display language when available, otherwise in English.
Future<void> openLegalDoc(BuildContext context, String doc, {String? lang}) {
  final name = lang == null ? legalDocName(doc) : '${doc}_$lang';
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => MarkdownScreen(
        title: t(doc == 'privacy' ? 'legal.privacy' : 'legal.terms'),
        load: () async {
          final text = await Legal.doc(name);
          // Only the Vietnamese and English texts are binding; they are not
          // machine translated. Other display languages get a note.
          final code = I18n.current.value;
          if (lang != null || code == 'vi' || code == 'en') return text;
          return '**${t('legal.fallback')}**\n\n$text';
        },
      ),
    ),
  );
}
