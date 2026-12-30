# MeetNote Privacy Policy

Version 1 · Effective 26 December 2026

MeetNote ("the app") records meetings, turns speech into text and writes reports with AI. It is published by GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), "we" below. This policy explains what data the app handles, where it goes and what choices you have. It applies to the Android and Windows editions that work with your own API keys. The edition sold on Google Play has its own policy.

## 1. Summary

- MeetNote has no account and no server of its own. We do not receive your recordings, transcripts, reports, voice prints or API keys.
- Everything you create is stored on your device. It leaves the device only when you use a feature that needs it: an online AI service you chose, Google Drive backup you turned on, or a file you share. Android's own phone backup may also copy it (section 5).
- Online AI services are reached directly from your device with your own API key. Each service handles the data under its own terms.
- Live translation while you record runs on your device, unless you choose translation by an online AI (section 4). On the device: On Windows, translating sends nothing to anyone. On Android it uses Google ML Kit: what is said is not sent to Google, but Google receives technical data about how the translation is used (section 5).
- The app has no ads and no tracking, we collect no usage statistics, and we do not sell or share personal data.

## 2. Who is responsible for what

- **You** decide who and what is recorded and which services receive it. For the people you record, you are the one collecting their personal data (the "controller" under laws such as the GDPR, Vietnam's Personal Data Protection Law and Japan's APPI). You must have a lawful basis, usually their consent, before you record, and you must answer their requests about their data.
- **We** build the app. We do not see or keep the meeting data the app processes. We only handle what you send us yourself, such as an email or a bug report.
- **AI providers and Google** process the data you send them, as independent companies under their own policies.

## 3. Data stored on your device

- Audio recordings, live and final transcripts, reports, summaries, memos, translations and notes.
- Meeting preparation: parties, people's names, roles and organisations, agenda, goals and documents you add. Meetings you schedule and their reminders.
- "My context": what you confirm about your work, such as your name, role, field and company, customers, projects, people you often meet and words you use. Once a week, for the first three months or for as long as you choose, the app compares it on your device with your meetings of the last 90 days and suggests changes. No AI is used for this and nothing is added until you agree.
- People you save, voice samples, and the voice prints the app computes from them on the device to recognise speakers. A voice print is biometric data; the app asks you to confirm the person agreed before keeping one.
- Sentences you choose to read aloud so that the app learns how your own words are misheard. They are checked on your device and are not sent anywhere, synced or backed up. You can delete them at any time. Only the corrected words made from them, as text, join your dictionary.
- The time you confirmed that participants agreed to be recorded, and the time and version of these terms you accepted.
- Glossary terms, terms with a fixed translation, corrections the app learned, projects, search history and settings.
- Your API keys, kept in the system's encrypted storage.
- A technical log of processing steps and errors, kept on the device for bug reports.

You can delete any meeting, person or voice print in the app, and you can set recordings to be deleted automatically after a number of days. A deleted meeting stays in the trash for 30 days and is then removed. What the app learned from a meeting (terms, names, corrections, entries of "My context") is kept apart and stays until you remove it in Settings.

Uninstalling the Android app deletes its data from the device, except files you saved elsewhere. On Windows your data is in the Documents\MeetNote folder, or the folder you chose, and stays there after uninstalling: delete the folder yourself if you no longer want it.

## 4. Data sent to online AI services

When you transcribe, analyse, translate or ask questions about a meeting with an online service, the app sends the audio and/or text directly from your device to the provider you chose, with your API key. During recording, live transcription sends audio as it is recorded if you chose an online live mode. If you choose translation by Soniox while people speak, Soniox translates from that audio and receives your glossary and the topic of the meeting; lines it leaves out, lines whose language it mistakes and lines outside those two languages are sent to the AI provider you chose, if any. If you choose live translation by AI, each line said, the few lines before it and the terms it holds are sent to the AI provider as you record.

With the transcript, the app sends what helps the AI understand it: the meeting's title and preparation, names, roles and organisations of the participants, the calendar event's title and invitees, glossary terms, and the entries of "My context", also when the customers or people in them did not take part in that meeting. To keep an entry from being sent, remove it.

- Google Gemini API: https://ai.google.dev/gemini-api/terms and https://policies.google.com/privacy
- Anthropic Claude API: https://www.anthropic.com/legal/privacy
- OpenAI API: https://openai.com/policies/privacy-policy
- OpenRouter: https://openrouter.ai/privacy (it forwards your request to the model provider you pick)
- AssemblyAI: https://www.assemblyai.com/legal/privacy-policy
- Soniox: https://soniox.com/privacy-policy

These providers may be located outside your country, often in the United States. Some free tiers allow the provider to use your data to improve its services or to have it read by people. Check your provider's terms, and use on-device speech recognition or a paid tier for confidential meetings. The app warns you when a meeting marked confidential is about to go to an online service.

On-device speech recognition sends no audio. Reports are still written by the online AI you chose, so the transcript text is sent for that.

## 5. Other features that use the network

- **Google Drive backup (optional):** after you sign in with Google, the app copies your meetings to your own Drive, limited to files the app created and its hidden app folder (scopes drive.file and drive.appdata). We cannot see your Drive.
- **Android phone backup:** if backup is turned on in your phone's settings, Android may copy the app's data (meetings, people, voice prints and settings, but not API keys) to your own Google account, up to 25 MB. This is a function of Android, not of the app, and we cannot see the copy. You can turn it off for the phone in Android's settings.
- **Live translation (Android):** Google ML Kit, a part of the app made by Google, translates on your device. What is said and its translation are not sent to Google. ML Kit does send Google technical data for diagnostics and usage analytics: device maker, model and Android version, app name and version, an identifier of this installation, speed, size of the input and output, errors, and the languages used. Google processes it under its own privacy policy: https://policies.google.com/privacy. We do not receive it. You can turn live translation off at any time while recording or in Settings. Details: https://developers.google.com/ml-kit/android-data-disclosure
- **Live translation (Windows):** the Hy-MT3 model translates on your own computer. What is said, its translation and usage data are sent nowhere.
- **Calendar (optional):** to show the meeting calendar, name a meeting and list its attendees, the app can read events from the calendar on your device or, on Windows if you sign in, from Google Calendar (read-only). When a report is written, the event's title and invitees go with the transcript to the AI provider you chose (section 4). They are sent nowhere else.
- **Downloads:** language packs, the speaker model and app updates (outside Google Play) are downloaded from GitHub. Translation languages on Android, and the fonts needed for a PDF, are downloaded from Google. The translation pack on Windows is downloaded from Hugging Face. GitHub, Google and Hugging Face receive your IP address and standard request data, as with any download.
- **Google user data:** MeetNote's use and transfer of information received from Google APIs adheres to the Google API Services User Data Policy, including the Limited Use requirements (https://developers.google.com/terms/api-services-user-data-policy). Drive and Calendar data is used only to provide backup, meeting details and your reports to you, is not used for advertising, is not sold, and is not used to train AI models.
- **Sharing:** files, emails and text you share (Word, PDF, ZIP, "Analyse in the Claude / Gemini / ChatGPT app") go to the app or person you pick, under their terms.
- **Bug reports:** only when you choose to send one. It contains the app version, device model, settings without keys, and recent processing steps and errors. It contains no audio or transcript unless you add them. You choose where it goes.

## 6. Permissions

- **Microphone:** to record meetings.
- **Screen / system audio capture:** only when you choose to record the sound of an online meeting playing on the device.
- **Accessibility service "call helper" (Android, not in the Google Play edition):** only so Android lets the app keep the microphone during phone and video calls. It reads no screen content and listens to no events. It is off until you turn it on.
- **Calendar:** read-only, as above.
- **Exact alarms (optional):** to remind you on time of a meeting you scheduled. Reminders are planned on your device. The app never starts a recording by itself.
- **Notifications, foreground service, battery optimisation:** to keep recording and processing running and to tell you when results are ready.

## 7. Legal bases (where the GDPR or similar laws apply)

We process almost no personal data ourselves. Where we do (a message or bug report you send us) the basis is our legitimate interest in answering you and fixing the app. For the meeting data the app processes for you, you choose the basis, normally the consent of the people recorded. Voice prints need explicit consent.

## 8. Retention

Data on your device stays until you delete it, the automatic deletion you set removes it, or you uninstall the app. Copies in your Google Drive stay until you delete them. Data sent to AI providers is kept according to their policies. Emails and bug reports you send us are kept as long as needed to answer them, and at most 2 years.

## 9. Security

API keys are kept in encrypted storage and never put in backups or bug reports. Connections to AI providers, Google and GitHub use HTTPS. Protect your device with a screen lock: anyone who can unlock it can open your meetings.

## 10. Your rights

Depending on where you live (for example the EU/EEA and UK under the GDPR, Vietnam under the Personal Data Protection Law No. 91/2025/QH15 and Decree 356/2025/ND-CP, Japan under the APPI, California under the CCPA/CPRA) you may have the right to access, correct, delete or export your data, to object or restrict processing, to withdraw consent and to complain to a data protection authority. Because the data is on your device and in accounts you control, you can do most of this yourself in the app. For data held by an AI provider or Google, contact that company. For anything else, contact us.

People who were recorded should contact the person who recorded them, who controls that recording.

## 11. Children

MeetNote is not meant for children. You must be at least 16, or have the consent of a parent or guardian where the law of your country requires it. We do not knowingly collect children's data.

## 12. Changes

When this policy changes in a way that matters, we change its version number and the app asks you to read and accept it again. You can ask us for an earlier version.

## 13. Contact

**GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD)**

Address: 18th Floor, CEO Tower, Lot HH2-1, Me Tri Ha Urban Area, Pham Hung Street, Tu Liem Ward, Hanoi, Vietnam

Email: info@wtemple.app
