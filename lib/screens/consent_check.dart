import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../edition.dart';
import '../l10n.dart';
import '../services/record_habits.dart';
import '../services/usage.dart';
import '../settings.dart';
import 'widgets.dart';

/// A short announcement to read out before recording, by spoken language.
/// It says what is recorded, why, that an AI service processes it, and
/// that anyone may say no.
const announcements = {
  'vi':
      'Xin phép mọi người: cuộc họp này sẽ được ghi âm và chép lời bằng AI '
      'để làm biên bản. Bản ghi chỉ dùng cho công việc của cuộc họp này và chỉ chia sẻ '
      'với người có liên quan. Nếu ai không đồng ý, xin cho biết để tôi không ghi âm.',
  'ja':
      '皆さま、本日の会議は議事録作成のため録音し、AIで文字起こしいたします。'
      '録音はこの会議の目的にのみ使い、関係者以外には共有しません。'
      'ご都合の悪い方がいらっしゃれば、録音はいたしませんのでお知らせください。',
  'en':
      'Before we start: this meeting will be recorded and transcribed by an '
      'AI service to prepare the minutes. The recording is only used for this '
      'meeting and only shared with the people concerned. If anyone does not agree, '
      'please say so and I will not record.',
  'ko':
      '시작하기 전에 알려 드립니다. 회의록 작성을 위해 이 회의를 녹음하고 AI로 '
      '받아 적습니다. 녹음은 이 회의 용도로만 쓰고 관련된 사람에게만 공유합니다. '
      '동의하지 않으시는 분은 말씀해 주시면 녹음하지 않겠습니다.',
  'zh':
      '開始前說明一下：為了製作會議紀錄，本次會議將錄音並由AI轉寫成文字。'
      '錄音只用於本次會議，只分享給相關人員。如有人不同意，請告訴我，我就不錄音。',
  'de':
      'Bevor wir beginnen: Dieses Meeting wird für das Protokoll aufgenommen '
      'und von einem KI-Dienst transkribiert. Die Aufnahme wird nur für dieses '
      'Meeting verwendet und nur mit den Beteiligten geteilt. Wenn jemand '
      'nicht einverstanden ist, sagen Sie es bitte, dann nehme ich nicht auf.',
  'es':
      'Antes de empezar: esta reunión se grabará y un servicio de IA la '
      'transcribirá para preparar el acta. La grabación solo se usa para esta '
      'reunión y solo se comparte con las personas implicadas. Si alguien no está de '
      'acuerdo, dígalo y no grabaré.',
  'pt':
      'Antes de começarmos: esta reunião será gravada e transcrita por um '
      'serviço de IA para preparar a ata. A gravação só será usada para esta '
      'reunião e só será partilhada com as pessoas envolvidas. Se alguém não '
      'concordar, diga e eu não gravo.',
};

/// The announcement of the commercial edition: speech becomes text on the
/// phone, and that text goes to an online AI service for the report.
/// Draft, to be checked by a lawyer with the legal documents.
const playAnnouncements = {
  'vi':
      'Xin phép mọi người: cuộc họp này sẽ được ghi âm, chép thành chữ và '
      'phân biệt người nói ngay trên máy của tôi. Phần chữ được gửi tới một dịch vụ AI trực tuyến để '
      'viết báo cáo. Bản ghi âm chỉ chia sẻ với người có liên quan. Nếu ai '
      'không đồng ý, xin cho biết để tôi không ghi âm.',
  'ja':
      '皆さま、本日の会議は録音し、私の端末で文字に起こして話者を区別します。'
      '議事録と報告書を作成するため、その文字データをオンラインのAIサービスに送信します。'
      '録音は関係者以外には共有しません。'
      'ご都合の悪い方がいらっしゃれば、録音はいたしませんのでお知らせください。',
  'en':
      'Before we start: this meeting will be recorded and turned into text on '
      'my device, which also tells the speakers apart. The text is sent to an online AI service that writes the '
      'report. The recording is only shared with the people concerned. If '
      'anyone does not agree, please say so and I will not record.',
  'ko':
      '시작하기 전에 알려 드립니다. 이 회의를 녹음하고 제 기기에서 글로 옮기며 화자를 구분합니다. '
      '보고서를 작성하기 위해 그 글을 온라인 AI 서비스로 보냅니다. '
      '녹음은 관련된 사람에게만 공유합니다. '
      '동의하지 않으시는 분은 말씀해 주시면 녹음하지 않겠습니다.',
  'zh':
      '開始前說明一下：本次會議將錄音，並在我的裝置上轉寫成文字、區分說話者。'
      '文字會傳送到線上AI服務，用來撰寫報告。錄音只分享給相關人員。'
      '如有人不同意，請告訴我，我就不錄音。',
  'de':
      'Bevor wir beginnen: Dieses Meeting wird aufgenommen und auf meinem '
      'Gerät in Text umgewandelt, der die Sprecher unterscheidet. Der Text wird an einen Online-KI-Dienst '
      'gesendet, der den Bericht schreibt. Die Aufnahme wird nur mit den '
      'Beteiligten geteilt. Wenn jemand nicht einverstanden ist, sagen Sie '
      'es bitte, dann nehme ich nicht auf.',
  'es':
      'Antes de empezar: esta reunión se grabará y se convertirá en texto en '
      'mi dispositivo, que también distingue a los hablantes. El texto se envía a un servicio de IA en línea que '
      'redacta el informe. La grabación solo se comparte con las personas '
      'implicadas. Si alguien no está de acuerdo, dígalo y no grabaré.',
  'pt':
      'Antes de começarmos: esta reunião será gravada e convertida em texto no '
      'meu dispositivo, que também distingue os falantes. O texto é enviado a um serviço de IA online que '
      'escreve o relatório. A gravação só será partilhada com as '
      'pessoas envolvidas. Se alguém não concordar, diga e eu não gravo.',
};

/// The same when the sound goes to an online service while people speak.
const playOnlineAnnouncements = {
  'vi':
      'Xin phép mọi người: cuộc họp này sẽ được ghi âm. Âm thanh được gửi tới '
      'dịch vụ trực tuyến để chép lời, phân biệt người nói và dịch, sau đó phần chữ được gửi tới '
      'dịch vụ AI để viết báo cáo. Bản ghi âm chỉ chia sẻ với người có liên '
      'quan. Nếu ai không đồng ý, xin cho biết để tôi không ghi âm.',
  'ja':
      '皆さま、本日の会議は録音します。文字起こし・話者の区別・翻訳のため音声をオンラインサービスに送信し、'
      '議事録と報告書を作成するため、その文字データをAIサービスに送信します。'
      '録音は関係者以外には共有しません。'
      'ご都合の悪い方がいらっしゃれば、録音はいたしませんのでお知らせください。',
  'en':
      'Before we start: this meeting will be recorded. The sound is sent to '
      'an online service that turns it into text, tells the speakers apart '
      'and translates it, and the '
      'text is sent to an AI service that writes the report. The recording is '
      'only shared with the people concerned. If anyone does not agree, '
      'please say so and I will not record.',
  'ko':
      '시작하기 전에 알려 드립니다. 이 회의를 녹음합니다. 글로 옮기고 화자를 구분하고 번역하기 위해 음성을 '
      '온라인 서비스로 보내고, 보고서를 작성하기 위해 그 글을 AI 서비스로 보냅니다. '
      '녹음은 관련된 사람에게만 공유합니다. '
      '동의하지 않으시는 분은 말씀해 주시면 녹음하지 않겠습니다.',
  'zh':
      '開始前說明一下：本次會議將錄音。聲音會傳送到線上服務，用來轉寫成文字、區分說話者並翻譯；'
      '文字再傳送到AI服務，用來撰寫報告。錄音只分享給相關人員。'
      '如有人不同意，請告訴我，我就不錄音。',
  'de':
      'Bevor wir beginnen: Dieses Meeting wird aufgenommen. Der Ton wird an '
      'einen Online-Dienst gesendet, der ihn in Text umwandelt, die Sprecher '
      'unterscheidet und übersetzt, '
      'und der Text an einen KI-Dienst, der den Bericht schreibt. Die '
      'Aufnahme wird nur mit den Beteiligten geteilt. Wenn jemand nicht '
      'einverstanden ist, sagen Sie es bitte, dann nehme ich nicht auf.',
  'es':
      'Antes de empezar: esta reunión se grabará. El sonido se envía a un '
      'servicio en línea que lo convierte en texto, distingue a los hablantes y lo traduce, y el texto a '
      'un servicio de IA que redacta el informe. La grabación solo se '
      'comparte con las personas implicadas. Si alguien no está de acuerdo, '
      'dígalo y no grabaré.',
  'pt':
      'Antes de começarmos: esta reunião será gravada. O som é enviado a um '
      'serviço online que o converte em texto, distingue os falantes e o traduz, e o texto a um '
      'serviço de IA que escreve o relatório. A gravação só será partilhada '
      'com as pessoas envolvidas. Se alguém não concordar, diga e eu não '
      'gravo.',
};

/// The announcement for [meetingLang], or for the interface language when
/// the meeting language is automatic or has no text of its own.
String announcementFor(String meetingLang) {
  final texts = !isPlayEdition
      ? announcements
      : Settings.instance.listensOnline
      ? playOnlineAnnouncements
      : playAnnouncements;
  return texts[meetingLang] ??
      texts[Settings.instance.effectiveUiLang] ??
      texts['en']!;
}

/// AI services that will receive the meeting's audio or text, as names.
/// Speech recognition on the device sends nothing, but the report is
/// always written by an online AI.
List<String> cloudServices(Settings s) {
  final ids = <String>{
    if (s.liveChoice != 'local') ...[?s.effectiveLive, s.effectiveStt],
    s.effectiveLlm,
  }..remove('local');
  return [for (final p in ids) providerLabel(p)];
}

/// Asks the user to confirm that everyone agreed to be recorded before a
/// recording starts. Skipped when the meeting's preparation already says
/// so, or when the user turned the reminder off; a confidential meeting
/// that goes to online AI services is still pointed out. On confirmation
/// the time is kept on [setup]. Returns false when the user backs out.
Future<bool> confirmRecordingConsent(
  BuildContext context,
  RecordSetup setup,
) async {
  final s = Settings.instance;
  final agreed = setup.prep?.consent == true;
  final confidential = setup.prep?.secrecy == 'confidential';
  if (agreed && !confidential) {
    setup.consentAt ??= DateTime.now();
    return true;
  }
  if (!isPlayEdition && !s.consentCheck && !confidential) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => ConsentDialog(
      meetingLang: setup.meetingLang,
      askConsent: !agreed,
      confidentialServices: confidential ? cloudServices(s) : null,
    ),
  );
  if (ok != true) return false;
  setup.consentAt ??= DateTime.now();
  return true;
}

/// The question before recording: everyone agreed? With a sample
/// announcement to read out and, for a confidential meeting, where its
/// sound and text will be sent.
class ConsentDialog extends StatefulWidget {
  const ConsentDialog({
    super.key,
    required this.meetingLang,
    this.askConsent = true,
    this.confidentialServices,
  });

  final String meetingLang;

  /// Whether to ask about consent (false when the preparation already
  /// says everyone agreed and only the confidential warning is left).
  final bool askConsent;

  /// Online AI services a confidential meeting would go to; null when the
  /// meeting is not confidential.
  final List<String>? confidentialServices;

  @override
  State<ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends State<ConsentDialog> {
  bool _dontAsk = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = announcementFor(widget.meetingLang);
    final services = widget.confidentialServices;
    return AlertDialog(
      scrollable: true,
      icon: Icon(Icons.record_voice_over_outlined, color: scheme.primary),
      title: Text(
        t(widget.askConsent ? 'consent_title' : 'consent_conf_title'),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.askConsent) ...[
            Text(t('consent_body')),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('consent_script'),
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('consent_copy'),
                        tooltip: t('consent_copy'),
                        icon: const Icon(Icons.copy, size: 20),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (!context.mounted) return;
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(content: Text(t('consent_copied'))),
                          );
                        },
                      ),
                    ],
                  ),
                  SelectableText(text, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
          // Where the sound goes.
          if (services == null && Settings.instance.listensOnline) ...[
            const SizedBox(height: 12),
            Row(
              key: const ValueKey('consent_online'),
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Icons.cloud_outlined, size: 20, color: scheme.primary),
                Expanded(
                  child: Text(
                    t(
                      Settings.instance.translatesWhileHearing
                          ? 'consent_online'
                          : 'consent_online_plus',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          if (services != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline, color: scheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t('consent_confidential')
                          .replaceAll('{p}', services.join(', ')),
                      style: TextStyle(color: scheme.onErrorContainer),
                    ),
                  ),
                ],
              ),
            ),
          ],
          // The commercial edition asks every time.
          if (widget.askConsent && !isPlayEdition)
            CheckboxListTile(
              key: const ValueKey('consent_dont_ask'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _dontAsk,
              onChanged: (v) => setState(() => _dontAsk = v ?? false),
              title: Text(
                t('consent_dont_ask'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.gavel_outlined, size: 18),
              label: Text(t('legal_guide')),
              onPressed: () => openLegalGuide(context),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const ValueKey('consent_ok'),
          onPressed: () {
            if (_dontAsk) Settings.instance.setBool('consentCheck', false);
            Navigator.pop(context, true);
          },
          child: Text(t(widget.askConsent ? 'consent_ok' : 'consent_conf_ok')),
        ),
      ],
    );
  }
}

/// Asks before a person's voice is kept as a voice print: it is biometric
/// data, kept only with that person's agreement.
Future<bool> confirmVoiceConsent(
  BuildContext context,
  List<String> names,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.fingerprint),
      title: Text(t('voice_consent_title')),
      content: Text(
        t('voice_consent_body').replaceAll('{n}', names.join(', ')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(t('voice_consent_skip')),
        ),
        FilledButton(
          key: const ValueKey('voice_consent_ok'),
          onPressed: () => Navigator.pop(c, true),
          child: Text(t('voice_consent_ok')),
        ),
      ],
    ),
  );
  return ok == true;
}

void openLegalGuide(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const LegalGuideScreen()));

/// Number of points in the legal guide (keys legal_1_t/legal_1_b ...).
const legalPoints = 8;

/// The points shown: the one on voice prints only where the app makes them.
final legalGuidePoints = [
  for (var i = 1; i <= legalPoints; i++)
    if (i != 6 || voicePrintsAllowed) i,
];

/// What to do to record meetings lawfully: consent, personal data, AI
/// services, voice prints, keeping and sharing, AI mistakes, other
/// countries. General guidance, not legal advice.
class LegalGuideScreen extends StatelessWidget {
  const LegalGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('legal_guide'))),
      body: Readable(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(t('legal_intro'), style: theme.textTheme.bodyLarge),
              const SizedBox(height: 12),
              for (final (n, i) in legalGuidePoints.indexed)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: scheme.primaryContainer,
                          child: Text(
                            '${n + 1}',
                            style: TextStyle(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t('legal_${i}_t'),
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(t('legal_${i}_b')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                t('legal_footer'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
