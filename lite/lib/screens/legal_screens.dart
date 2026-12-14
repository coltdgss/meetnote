import 'package:material_ui/material_ui.dart';

import '../legal.dart';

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
    final t = Theme.of(context).textTheme;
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
            Text('MeetNote Lite', style: t.headlineMedium),
            const SizedBox(height: 4),
            const Text('Ghi âm và chép lời cuộc họp, ngay trên điện thoại.'),
            const SizedBox(height: 24),
            point(Icons.phone_android, noticeOnDevice),
            point(Icons.record_voice_over, noticeRecordingConsent),
            point(Icons.fact_check_outlined, noticeAccuracy),
            point(Icons.send_outlined,
                'Khi bạn bấm Gửi cho AI hoặc chia sẻ, $noticeSendOut'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => openLegalDoc(context, 'privacy_vi', 'Chính sách quyền riêng tư'),
                  child: const Text('Chính sách quyền riêng tư'),
                ),
                TextButton(
                  onPressed: () => openLegalDoc(context, 'terms_vi', 'Điều khoản sử dụng'),
                  child: const Text('Điều khoản sử dụng'),
                ),
              ],
            ),
            CheckboxListTile(
              value: _agree,
              onChanged: (v) => setState(() => _agree = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Tôi từ 18 tuổi trở lên, đã đọc và đồng ý với Chính sách quyền '
                'riêng tư và Điều khoản sử dụng.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _agree
                  ? () async {
                      await Legal.accept();
                      widget.onAccepted();
                    }
                  : null,
              child: const Text('Bắt đầu dùng'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> openLegalDoc(BuildContext context, String name, String title) =>
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LegalDocScreen(name: name, title: title)),
    );

class LegalDocScreen extends StatelessWidget {
  const LegalDocScreen({super.key, required this.name, required this.title});
  final String name;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: FutureBuilder<String>(
        future: Legal.doc(name),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: _render(context, snap.data!),
            ),
          );
        },
      ),
    );
  }

  /// A small reader for the few Markdown forms the legal texts use.
  static List<Widget> _render(BuildContext context, String md) {
    final t = Theme.of(context).textTheme;
    String plain(String s) => s.replaceAll('**', '');
    final out = <Widget>[];
    for (final raw in md.split('\n')) {
      final l = raw.trimRight();
      if (l.isEmpty) {
        out.add(const SizedBox(height: 8));
      } else if (l.startsWith('# ')) {
        out.add(Text(plain(l.substring(2)), style: t.titleLarge));
      } else if (l.startsWith('## ')) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(plain(l.substring(3)), style: t.titleMedium),
        ));
      } else if (l.startsWith('|')) {
        if (RegExp(r'^\|[\s\-|]+\|$').hasMatch(l)) continue;
        final cells = l.split('|').map((c) => c.trim()).where((c) => c.isNotEmpty);
        out.add(Text('• ${plain(cells.join(' · '))}'));
      } else if (l.startsWith('- ')) {
        out.add(Text('• ${plain(l.substring(2))}'));
      } else {
        out.add(Text(plain(l)));
      }
    }
    return out;
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quyền riêng tư và điều khoản')),
      body: ListView(
        children: [
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Dữ liệu của bạn'),
            subtitle: Text(noticeOnDevice),
          ),
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: const Text('Chính sách quyền riêng tư'),
            onTap: () => openLegalDoc(context, 'privacy_vi', 'Chính sách quyền riêng tư'),
          ),
          ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: const Text('Điều khoản sử dụng'),
            onTap: () => openLegalDoc(context, 'terms_vi', 'Điều khoản sử dụng'),
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: const Text('Privacy Policy (English)'),
            onTap: () => openLegalDoc(context, 'privacy_en', 'Privacy Policy'),
          ),
          ListTile(
            leading: const Icon(Icons.translate),
            title: const Text('Terms of Use (English)'),
            onTap: () => openLegalDoc(context, 'terms_en', 'Terms of Use'),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text('Giấy phép mã nguồn mở'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'MeetNote Lite',
            ),
          ),
        ],
      ),
    );
  }
}
