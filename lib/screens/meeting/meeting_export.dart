part of '../meeting_screen.dart';

/// Sharing, exporting and emailing the meeting, and linking it to a
/// calendar event.
mixin _MeetingExport on State<MeetingScreen> {
  Meeting? get _m;

  /// Lets the user pick the calendar event of the meeting's day, then
  /// takes its name (unless the user named the meeting) and its people.
  Future<void> _linkEvent() async {
    final m = _m!;
    final messenger = ScaffoldMessenger.of(context);
    if (!Settings.instance.calendarLink) {
      messenger.showSnackBar(SnackBar(content: Text(t('calendar_off'))));
      return;
    }
    final day = DateTime(m.createdAt.year, m.createdAt.month, m.createdAt.day);
    final events = CalendarService.instance.events(
      day,
      day.add(const Duration(days: 1)),
    );
    final e = await showDialog<CalendarEvent>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('link_event')),
        children: [
          FutureBuilder<List<CalendarEvent>>(
            future: events,
            builder: (c, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('calendar_failed')),
                );
              }
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: LinearProgressIndicator(),
                );
              }
              final list = snap.data!.where((e) => !e.allDay).toList();
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(t('no_events')),
                );
              }
              String hm(DateTime d) =>
                  '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final e in list)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, e),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.title.isEmpty ? '—' : e.title),
                        subtitle: Text(
                          '${hm(e.start)}–${hm(e.end)}'
                          '${e.attendees.isEmpty ? '' : ' · ${e.attendees.length} ${t('attendees').toLowerCase()}'}',
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
    if (e == null || !mounted) return;
    setState(() => applyEvent(m, e));
    await MeetingStore.instance.save(m);
  }

  /// Asks which language the document goes out in, before it is made.
  /// The report's own language costs nothing; another language is
  /// translated from the report once (one AI request, no new analysis)
  /// and kept for next time. Returns the meeting as it should be written
  /// out, or null when the user closed the question or translation failed.
  Future<Meeting?> _inLang() async {
    final m = _m!;
    if (m.analysis == null) return m;
    final from = docLangOf(m);
    final saved = {
      if (m.analysis?['translations'] case final Map all)
        for (final l in all.keys)
          if (savedTranslation(m, '$l') != null) '$l',
    };
    final pick = await pickOutLang(
      context,
      title: t('out_lang_title'),
      from: from,
      saved: saved,
    );
    if (pick == null || !mounted) return null;
    if (pick == from) return m;
    final messenger = ScaffoldMessenger.of(context);
    try {
      Map<String, dynamic> a;
      final ready = savedTranslation(m, pick);
      if (ready != null) {
        a = ready;
      } else {
        final s = Settings.instance;
        Usage.instance.check(
          free: s.isFree,
          newMeeting: false,
          requests: 1,
          providers: {s.effectiveLlm},
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(t('out_lang_working')),
            duration: const Duration(minutes: 2),
          ),
        );
        a = await reportIn(Analyzer.fromSettings(s), m, pick, from: from);
        await MeetingStore.instance.save(m);
        messenger.hideCurrentSnackBar();
      }
      return Meeting.fromJson(m.toJson())..analysis = a;
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('${t('out_lang_failed')} ${sayError(e)}')),
        );
      return null;
    }
  }

  Future<void> _share() async {
    final m = await _inLang();
    if (m == null) return;
    SharePlus.instance.share(
      ShareParams(text: meetingMarkdown(m), subject: displayTitle(m)),
    );
  }

  /// Sends the meeting in one tap through the system share sheet (email,
  /// Zalo, Drive...): a Word file where each part of the story carries its
  /// fixed explanation next to what was said, with the short summary as
  /// the message text. Built from the analysis already made: no AI call.
  Future<void> _shareStory() async {
    final m = await _inLang();
    if (m == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (m.analysisStale) {
      messenger.showSnackBar(SnackBar(content: Text(t('stale_report'))));
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}${_fileName(m)}.docx');
    await f.writeAsBytes(
      markdownToDocx(storyMarkdown(m), title: displayTitle(m)),
      flush: true,
    );
    final brief = meetingBrief(m);
    await shareWithAiPrompt(
      paths: [f.path],
      subject: displayTitle(m),
      text: brief.isEmpty ? displayTitle(m) : brief,
      aiPrompt: _promptFor(_aiReport ?? aiReports.first, lang: docLangOf(m)),
    );
  }

  /// Shows the short summary (opening, key points, conclusion) with Copy
  /// and Share, so it can be pasted into a chat or sent as a message.
  Future<void> _shareBrief() async {
    final m = await _inLang();
    if (m == null || !mounted) return;
    final text = meetingBrief(m);
    if (text.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('brief')),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The report predates the user's transcript edits: say so
                // before it is sent.
                if (m.analysisStale)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      t('stale_report'),
                      style: TextStyle(color: Theme.of(c).colorScheme.error),
                    ),
                  ),
                SelectableText(text),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'copy'),
            child: Text(t('brief_copy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'share'),
            child: Text(t('share_file')),
          ),
        ],
      ),
    );
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: text));
      messenger.showSnackBar(SnackBar(content: Text(t('brief_copied'))));
    } else if (action == 'share') {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: displayTitle(m)),
      );
    }
  }

  /// The kind of report chosen for the AI app, and whether it was sent.
  AiReport? _aiReport;
  bool _aiSent = false;

  /// The instructions for [r] about this meeting. [lang] is the language
  /// of the report, the meeting's own choice when left out.
  String _promptFor(AiReport r, {String? lang}) {
    final s = Settings.instance;
    return aiPrompt(
      r,
      lang ?? reportLangFor(_m!.outputLang ?? s.outputLang, _m!.meetingLang),
      uiLang: s.effectiveUiLang,
      mark: exportMarkOn,
    );
  }

  /// Step 1: the kind of report. Its instructions are copied at once, so
  /// they can be pasted anywhere, and the bar points at the send button.
  Future<bool> _pickAiReport() async {
    final r = await pickAiReport(context, prompt: _promptFor);
    if (r == null || !mounted) return false;
    setState(() {
      _aiReport = r;
      _aiSent = false;
    });
    final s = Settings.instance;
    await s.set('aiRecent', rememberReport(s.aiRecent, r.id));
    await Clipboard.setData(ClipboardData(text: _promptFor(r)));
    return true;
  }

  /// Step 2: sends the transcript with the chosen instructions to an AI
  /// app the user already has (Claude, Gemini, ChatGPT): their plans come
  /// without an API key, so this is how they analyse at no API cost.
  ///
  /// The instructions travel as the message text, so they wait in the chat
  /// box. Apps that drop the text of a shared file still find them at the
  /// top of the file and on the clipboard.
  Future<void> _sendToAi() async {
    // Sent without choosing: ask first, then the button glows.
    if (_aiReport == null) {
      await _pickAiReport();
      return;
    }
    final m = _m!;
    final prompt = _promptFor(_aiReport!);
    final text =
        '$prompt\n\n'
        '${transcriptForPrompt(m, glossary: Settings.instance.contextText)}';
    if (isDesktop) {
      if (await _openChatWeb(text) && mounted) setState(() => _aiSent = true);
      return;
    }
    final apps = await installedAiApps();
    if (!mounted) return;
    AiApp? app;
    // The commercial edition always says where the text goes first.
    if (apps.isNotEmpty || isPlayEdition) {
      app = await pickAiApp(context, apps);
      if (app == null) return;
    }
    // Again: something else may have been copied since step 1.
    await Clipboard.setData(ClipboardData(text: prompt));
    final f = await _tempFile(
      '${_fileName(m)} - transcript.txt',
      utf8Bytes(text),
    );
    await shareWithAiPrompt(
      paths: [f.path],
      subject: displayTitle(m),
      text: prompt,
      aiPrompt: prompt,
      app: app?.id,
      toast: t('chat_app_hint'),
    );
    if (mounted) setState(() => _aiSent = true);
  }

  /// On a computer the chat apps are web pages (or apps that do not take
  /// shared files): the transcript with its instructions goes on the
  /// clipboard and the chosen chat opens in the browser, ready to paste.
  /// False when the user closed the question.
  Future<bool> _openChatWeb(String text) async {
    final pick = await showDialog<(String, String)>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(t('chat_app_pick')),
        children: [
          for (final (name, url) in chatWebApps)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, (name, url)),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.open_in_new),
                title: Text(name),
              ),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return false;
    final (name, url) = pick;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(
          (opened ? t('chat_app_web_hint') : t('chat_app_web_open'))
              .replaceAll('{x}', name)
              .replaceAll('{u}', url),
        ),
      ),
    );
    return true;
  }

  /// Sends the director's report as a Word or PDF file through the system
  /// share sheet. Made from the saved report: no AI call.
  Future<void> _sendExec({required bool pdf}) async {
    final m = _m!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final title = '${execOf(m)!['title']}';
      final md = execMarkdown(m);
      final f = await _tempFile(
        '${_fileName(m)} - ${safeFileName(t('tab_exec'))}.${pdf ? 'pdf' : 'docx'}',
        pdf
            ? await reportPdf(
                md,
                title: title,
                preferJapanese: docLangOf(m) == 'ja',
                compact: true,
              )
            : markdownToDocx(md, title: title, compact: true),
      );
      await SharePlus.instance.share(
        ShareParams(files: [XFile(f.path)], subject: title),
      );
    } catch (e) {
      debugPrint('director report not sent: $e');
      messenger.showSnackBar(
        SnackBar(content: Text(t(pdf ? 'pdf_failed' : 'exec_failed'))),
      );
    }
  }

  /// Opens the send / save-as-file dialog for this meeting, in the
  /// language the user picks for the files.
  Future<void> _sendFiles() async {
    final m = await _inLang();
    if (m == null || !mounted) return;
    await sendMeetings(context, [m]);
  }

  /// Emails the minutes: a short text in the body and the full report
  /// attached. The attachment is made in the background, then the mail app
  /// opens; nothing waits behind a spinner.
  Future<void> _email() async {
    final m = await _inLang();
    if (m == null || !mounted) return;
    final s = Settings.instance;
    final input = await showDialog<({String to, String attach})>(
      context: context,
      builder: (_) => _EmailDialog(
        initialTo: m.attendees.any((a) => a.email.contains('@'))
            ? [
                for (final a in m.attendees)
                  if (a.email.contains('@')) a.email,
              ].join(', ')
            : s.emailTo,
      ),
    );
    if (input == null || !mounted) return;
    final to = parseRecipients(input.to);
    if (m.attendees.isEmpty && input.to.trim() != s.emailTo) {
      s.set('emailTo', input.to.trim());
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(content: Text(t('email_making'))));
    try {
      File? file;
      var mime = 'application/pdf';
      final md = meetingMarkdown(m);
      if (input.attach == 'pdf') {
        final bytes = await reportPdf(
          md,
          title: displayTitle(m),
          preferJapanese: docLangOf(m) == 'ja' || s.uiLang == 'ja',
        );
        file = await _tempFile('${_fileName(m)}.pdf', bytes);
      } else if (input.attach == 'docx') {
        mime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        file = await _tempFile(
          '${_fileName(m)}.docx',
          markdownToDocx(md, title: displayTitle(m)),
        );
      }
      final r = await openEmail(
        to: to,
        subject: displayTitle(m),
        body: emailBody(m, attached: file != null),
        attachment: file,
        mime: mime,
      );
      messenger.hideCurrentSnackBar();
      if (r != 'sent') {
        messenger.showSnackBar(
          SnackBar(
            content: Text(t(r == 'manual' ? 'email_manual' : 'email_none')),
            duration: const Duration(seconds: 10),
          ),
        );
      }
    } catch (e) {
      debugPrint('email failed: $e');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              t(input.attach == 'pdf' ? 'pdf_failed' : 'email_none'),
            ),
          ),
        );
    }
  }

  Future<File> _tempFile(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// Shares the dated action items as a calendar file.
  Future<void> _shareIcs() async {
    final m = _m!;
    final ics = actionItemsIcs(m);
    if (ics == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('ics_none'))));
      return;
    }
    await _shareFile('${_fileName(m)}.ics', utf8Bytes(ics));
  }

  Future<void> _shareFile(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$name');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], subject: displayTitle(_m!)),
    );
  }

  /// A file name from the meeting title, safe on every system.
  String _fileName(Meeting m) => safeFileName(displayTitle(m));
}
