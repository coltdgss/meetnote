# Privacy Policy – MeetNote Lite

Draft 4, 15 December 2026. To be reviewed by a lawyer before release.

Developer: [COMPANY / DEVELOPER NAME]
Contact: support@wtemple.app

## 1. Summary

- Recordings and transcripts stay on your phone. We do not receive, store or see them.
- No account and no third-party analytics or tracking.
- The free version shows small Google AdMob ads on the meetings list and the language packs page, never while recording. Recordings and transcripts never go to ads (section 9). You can pay once to remove ads.
- If you turn it on, the app backs up meetings to your own Google Drive. Copies go straight to Google, not through any server of ours (section 7).
- Optional transcription quality statistics: numbers only, kept on the phone, never sent automatically. You can choose to email a report to support@wtemple.app (see section 6).
- The network is used to download language packs when you tap, fetch PDF fonts when needed, show ads, buy ad removal through Google Play, and back up to Google Drive if you turn it on (section 4).
- Recordings and transcripts leave your phone only when you choose Share, Send to AI, send the statistics report and press Send in your own mail app, or turn on backup to your own Google Drive.

## 2. Data the app handles

| Data | Purpose | Where it is kept |
|---|---|---|
| Microphone audio | Recording meetings | The app's private folder on your phone |
| Transcripts, meeting and project names, speaker names you set | Showing, editing, exporting | Same |
| Prompt templates, language choice | Remembering settings | Same |
| Quality statistics counts (only if you turn them on) | For you to view and choose to send to the developer | Same (see section 6) |
| The statistics report and your email address (only if you email it yourself) | Improving accuracy, replying to you if needed | Our support@wtemple.app mailbox (see section 6) |
| Meeting copies: meeting details, transcripts, recordings (if you choose), your word lists (only if you turn on backup) | Keeping meetings if you lose or change phones | A "MeetNote Lite" folder in your own Google Drive (see section 7) |
| The email address of the Google account you back up to | Showing you where copies go | The phone only |
| IP address, app and ad interactions, diagnostics, device identifiers (app set ID) | Collected by Google's ads SDK to show ads, measure them and prevent fraud | Google (see section 9) |
| The ad removal purchase | Remembering that you removed ads | Google Play handles payment; the app only stores "bought" on the phone |
| Temporary voice features | Grouping lines by speaker (Speaker 1, 2…) | Memory only during transcription; never stored, never used to identify anyone |

We do not collect your name, email, phone number, location, contacts or advertising ID, and we never receive card or payment details. The app blocks access to the Android advertising ID. We learn your email address (and display name, if any) only when you email us yourself.

## 3. Where transcription happens

All transcription runs on your phone, in one of two ways:

1. **Your phone's built-in recogniser.** On Android the app uses Google's on-device speech recognition service in on-device mode. Missing languages are downloaded by the system with your approval. That service belongs to Google and is governed by Google's terms and privacy policy; Google may collect usage or diagnostic information under its own policy, outside our control.
2. **The app's language packs.** Open-source models (Apache-2.0) that you choose to download, running entirely on your phone.

## 4. Network

The app's own code connects only to:
- github.com (language packs, when you tap download),
- Google's fonts.gstatic.com (PDF fonts, only when your phone cannot make a PDF itself),
- Google's www.googleapis.com (only if you turn on backup: sending copies to your Google Drive and getting them back when you tap).

Google's ads SDK (section 9) and Google Play (when you buy ad removal) also connect to Google's servers themselves. As with any connection, these servers see your IP address.

## 5. When you share or send to AI

When you share a file or use Send to AI (ChatGPT, Gemini, Claude, messaging, email, Drive…), the transcript leaves your phone and is handled by the app you chose under its own terms and policy. We get no copy. Do not send confidential material or other people's sensitive information without permission.

## 6. Transcription quality statistics (optional)

You can turn on **Keep transcription quality statistics** in Settings > Privacy & legal. It is off by default.

- When on, the app only counts numbers on your phone, per language and engine: meetings transcribed, minutes, lines transcribed again, lines corrected, language changes, quiet and distortion warnings, recording hold-ups and parts that could not be noise-cleaned (with the near/far mic mode and how strong the phone is: low, mid or high), errors by kind (the kind's name only, never the error's content), and the day counting started.
- To pick the best way to record on your phone, the app reads how many microphones it has, its memory, its processor cores and which sound filters it offers. This stays on your phone and is never sent; a report only says low, mid or high.
- The statistics never include transcript text, corrected words, your word list, meeting or people's names, audio, a device ID or times of day.
- The statistics are never sent automatically, and we run no server that receives them.
- Sending a report is up to you and never required. When you tap **Send report by email**, the app shows the whole email and the recipient (support@wtemple.app). If you agree, the app opens your own mail app with the message filled in. It is sent only when you press Send in that mail app. MeetNote Lite itself sends nothing over the network. You can also choose to send it another way (a messaging app and so on).
- When you send it, we receive: the report (only the numbers described above) and the email address you send from, with a display name if your mail app adds one. The email passes through your email provider and ours, whose servers may be in other countries.
- We use reports only to improve the app's accuracy, and your email address only to reply to you when needed. We do not use it for marketing, sell it or pass it to anyone else.
- We keep these emails for at most 24 months, then delete them. You can ask us to delete them sooner, or ask what we hold, by emailing support@wtemple.app.
- You can delete the statistics at any time with **Delete statistics**. Turning the feature off also deletes them.

## 7. Backup

Android auto-backup is turned off. You can turn on **Back up to Google Drive** in Settings > Storage & cleanup. It is off by default.

- When you connect, Google asks you to let the app use Google Drive. The app asks only for access to files it creates itself; it cannot see, read or change anything else in your Drive.
- The app makes a "MeetNote Lite" folder in your Drive, one folder per meeting, with the meeting details, transcripts (including the original), recordings (you can leave them out) and your word lists.
- Copies go straight from your phone to Google over an encrypted connection. We have no server in between and receive no copy. Google keeps the copies under Google's terms and privacy policy, and they count towards your Drive storage.
- By default backup runs only on Wi-Fi. Backup runs while the app is open. The app shows and stores on the phone the email address of the Google account you use, so you know where copies go.
- Tap **Get meetings back from Drive** on a new phone to download meetings that are not on it.
- Deleting a meeting on the phone does not delete its copy in Drive. Delete it in Drive yourself if you wish.
- Tap **Disconnect** to stop backup and take back the app's access. Copies already made stay in your Drive until you delete them. You can also remove access in your Google account settings.
- Recordings hold other people's voices. Turn on backup only if storing recordings in your Drive fits what you told the participants.

## 8. Retention and deletion

- Data stays on your phone until you delete it. The app never deletes meetings by itself.
- Meetings you move to the trash are kept for 30 days, then deleted for good.
- Uninstalling the app deletes all of its data on the phone. Copies in your Google Drive (if any) stay until you delete them.

## 9. Advertising and ad removal

- The free version shows a small ad banner from Google AdMob, only on the meetings list and the language packs page. There are no ads while recording, on a meeting's page, on the search page or when you send a transcript.
- Recordings, transcripts, meeting and project names and your word lists are never passed to Google AdMob or any advertising partner. The ad code is kept separate and cannot reach meeting data. Ads are not based on what your meetings contain.
- The app asks for non-personalised ads. Where the law requires it (for example in Europe and the UK), the app shows Google's consent message before loading ads; you can change your choice in Settings > Ads > Ad choices.
- Google's ads SDK itself collects the IP address (which may be used to estimate a rough location), app and ad interactions, diagnostics and device identifiers (such as the app set ID), for showing ads, measurement and fraud prevention, under Google's policies. This data is encrypted in transit. The app blocks access to the Android advertising ID.
- You can pay once through Google Play to remove ads. Google Play handles the payment; we never receive card or payment details. The app only stores on the phone that you bought it, and uses Google Play to restore it on a new phone.

## 10. Children

The app is meant for people aged 18 and over and is not directed at children.

## 11. Your rights

Your data is on your phone (and in your own Google Drive if you turn on backup), so you can view, edit, export and delete it at any time. You have the rights given by Vietnam's Personal Data Protection Law, Japan's Act on the Protection of Personal Information and the law where you live. For the report and email address you sent us, you can ask for access, correction or deletion by emailing support@wtemple.app. Send any other questions there too.

## 12. Other people in the meeting

Participants' voices and words are their personal data too. You are responsible for telling them and getting their consent before recording, and for using the recording only for the purpose you told them.

## 13. Changes

When this policy changes, the app will show a notice and ask you again.
