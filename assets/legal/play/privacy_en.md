# Meet Note Privacy Policy

Version 1 · Last updated 31 December 2026

Meet Note ("the app") records meetings, turns speech into text and writes reports with AI. It is published by GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), "we" below. This policy covers the edition of the app sold on Google Play and the server behind it.

## 1. Summary

- Recordings, transcripts and reports are stored on your device. Our server never receives audio. Android's own phone backup may also copy app data to your Google account (section 6).
- On the free plan, speech becomes text on your device and the sound is sent to nobody. **With a paid plan or its free trial, the sound of a meeting goes from your device straight to our speech provider, Soniox, while you record**, to be transcribed and, with Premium, translated. You can switch this off (section 4).
- When you ask AI for a report, a translation or an answer, the text needed for it goes through our server to our AI provider. Our server passes it on and does not store it. The only text we keep is what you choose to send us: a report of bad AI content, a suggestion, or, if you turn it on, words you corrected in a transcript (section 5).
- You need no account. The app uses a random key made for each installation, and we do not ask for your name or email.
- Live translation on your device, which the free plan always uses, runs with Google ML Kit. What is said is not sent to Google, but Google receives technical data about how the translation is used (section 6).
- There are no ads and no advertising tracking, and we do not sell personal data. We receive anonymous usage counts, corrected words and ratings only if you turn sharing on. It is off at first, and the app works the same without it.

## 2. Who is responsible for what

- **You** decide who and what is recorded. For the people you record, you are the one collecting their personal data (the "controller" under laws such as the GDPR and Vietnam's Law on Personal Data Protection). You need a lawful basis, usually their consent, before you record.
- **We** act on your instructions ("processor") when the app sends meeting sound to Soniox and our server passes meeting text to the AI provider. We are the controller for the small set of server data in section 5 and for messages you send us.
- **Google** handles your payment and your Google Play account under its own policy.

## 3. Data stored on your device

- Audio recordings, transcripts, reports, summaries, memos, translations and notes.
- Meeting preparation: names, roles and organisations, agenda, goals and documents you add.
- People you save: name, and the role or organisation you add. The app keeps no voice prints and does not recognise who a person is by their voice.
- Speaker labels: after a meeting transcribed on your device, the app compares the voices in that recording to mark who speaks as "Speaker A", "Speaker B". This runs on your device. What it works out about each voice is held in memory for this only and is deleted when it is done: it is not saved, not sent to anyone and not compared with other meetings. The labels, and the names you give them, stay in the transcript.
- Sentences you choose to read aloud so that the app learns how your own words are misheard. They are checked on your device, never sent to us or to anyone, and left out of Android's backup. You can delete them at any time under "Read aloud for better transcripts". Only the corrected words made from them, as text, join your dictionary.
- When you confirmed that participants agreed to be recorded, and when you accepted the terms.
- Meetings you schedule and their reminders.
- "My context": what you confirm about your work, such as your name, role, field and company, customers, projects, people you often meet, words you use and how you like reports. Once a week, for the first three months or for as long as you choose, the app compares it on your device with your meetings of the last 90 days and suggests changes. No AI is used for this, nothing is sent to us, and nothing is added until you agree. You can remove entries and turn the weekly suggestions off.
- Glossary, translated terms, corrections, projects, search history and settings.
- A technical log for bug reports.

You can delete any of this in the app. A deleted meeting stays in the app's trash for 30 days and is then removed. What the app learned from a meeting (terms, names, corrections and entries of "My context") is kept apart and stays until you remove it. Uninstalling removes the app's data from the device, except files you saved elsewhere. A copy made by Android's own backup is kept in your Google account (section 6).

## 4. Sound and text sent to our providers

**Online transcription (paid plans and their free trial) and translation (Premium).** While you record, the app sends over an encrypted connection straight to **Soniox, Inc.** (United States):

- the sound of the meeting. After a break in the network, up to 30 seconds from just before it are sent again. When a new connection is opened during a meeting, a few seconds of each speaker heard so far (up to 6 speakers) are sent again too, so that the speaker labels stay the same. The app holds these seconds in memory only and deletes them when the recording ends;
- the languages of the meeting, its topic, and words to listen for, so that they are written correctly: terms from your meeting preparation, glossary and dictionary, and names of participants and of people the app knows from the project or that you saved;
- a random number for the connection. We do not send it who you are or anything about your purchase.

Soniox turns the sound into text, tells the speakers of that meeting apart as "Speaker 1", "Speaker 2", translates with Premium, and returns the result to your device. Our server gives the app a short-lived key for each connection and receives neither the sound nor the text. Soniox states that it does not store the sound or the text of live transcription and does not use them to train its models. See https://soniox.com/policies/privacy-policy and https://soniox.com/policies/terms-of-service

The sound is not sent when you use the free plan, when the minutes of your plan are used up, when there is no network, when you record with another setting than "Online", or when you import a file: your device then transcribes. If you tap "Redo with Soniox" on a part that the device transcribed, the sound of that part is sent as well. To keep all sound on your device with a paid plan, choose "On device" for live transcription in Settings, Recording. The question the app asks before a recording says so too, unless you already confirmed consent in the meeting's preparation.

**AI reports, translations and answers.** When you make a report, an AI translation or AI notes during recording, or ask a question, the app sends over an encrypted connection:

- the transcript text, or the part needed;
- meeting details you entered or allowed: title, participants' names, roles and organisations, agenda and notes, the calendar event title and invitees, and glossary terms;
- the entries of "My context", also when the customers or people in them did not take part in that meeting. They help the AI understand names and references. To keep an entry from being sent, remove it from the page;
- your instruction and the language of the answer.

No audio is part of this.

Our server passes this to **Anthropic, PBC** (United States), which runs the Claude AI models, and returns the answer. We do not write the text or the answer to our database or logs. Anthropic normally deletes inputs and outputs within 30 days. It may keep them longer to enforce its usage policy (up to 2 years for content its safety systems flag) or where the law requires. See https://www.anthropic.com/legal/privacy and https://privacy.claude.com

If you do not want anything to leave the device, use only recording, on-device transcription and on-device live translation. They work without the AI features.

## 5. Data our server keeps

- A random installation number, a one-way hash of its key, the day it was made and the day it was last used.
- AI minutes, number of requests and AI cost used per period, and online minutes used past the allowance, which are taken off the next period. For each meeting: a scrambled number, its length and the day, so the same meeting is not counted twice.
- For each connection to online transcription: a random number, the scrambled number of the meeting, the plan, when it was opened, how long it lasted, whether it translated, the installation it was opened from, and, for a part transcribed again, where it begins and ends. Every night, and sooner when much is not confirmed, we compare the lengths with the usage list Soniox keeps for our account, to count minutes correctly and stop abuse. It holds no sound and no words.
- If you subscribe or buy a plan for several years: the Google Play purchase token, product, status, start of the next period, price and currency; when the trial and the first paid period began; the billing country Google Play gives us; and, if it ends, the date, whether you, the payment system or we ended it, and the reason you pick in Google Play's list (not what you type there). If you buy extra AI minutes: the purchase token, when you bought them, how many, the country, and whether the purchase was refunded. We ask Google Play about a subscription in use about once a day, and every night for the list of refunded purchases. When you turn the plan on for a device, we keep the time for 30 days, without saying which device, to limit sharing. We do not receive your name, email or card details from this.
- Statistics about subscribers: every night our server uses the subscription records and the days on which meetings were processed to count how many subscribers use the app often, less often or no longer, by starting week, plan and country. We store only the counts, for groups of at least 10 people, not which group you are in. We use them to improve the app and plan our business, not to make decisions about you.
- Daily totals for the whole service, such as the number of reports. If you turn on "Share anonymous usage counts", your app adds to those totals. They cannot be traced to a person or an installation.
- If you use "Report AI content": the reason you pick, whether it was a report or an answer, the day, your note, and the AI text if you choose to include it. We store it under a random report number, not with your installation number. We read these reports to improve the AI's instructions and filters. Please leave out names and other private details that are not needed.
- If you turn on "Share corrected words and ratings": each word or short phrase you correct in a transcript made on your device, as it was and as you corrected it, with its language, the day you agreed, the version of the wording you agreed to and the day we received it. We store these under a random sharing number made only for this, not with your installation number. They never include audio, whole sentences, the meeting's name or the date of the meeting, and nothing is shared from meetings you marked confidential. The app leaves out digits, addresses, words written like names, and the names and terms it knows, but it can miss one. A corrected word waits on your device for a day, so that you can remove it before it is sent. If you rate a transcript, only the daily total for that language and rating goes up.
- What we do with corrected words: when at least 3 people made the same correction, we review it, and if we accept it, the app corrects that word for all users. We do not use transcripts from online speech services, or text written by AI, for this.
- If you send a suggestion: its topic, your text and the day, under a random number, not with your installation number.

- Installation code: the first eight characters of the installation number are shown in the app on the pages about your plan and about the app. If a picture of those pages is published against the terms, or the service is misused, we can find the installation it came from and pause it. The code does not tell us who you are and is never put in your recordings, transcripts, reports or exported files.
- If an installation sends far more requests than a person using the app can, our server pauses its AI features and plan updates for a while and keeps its installation or subscription number until the pause ends. If you think this happened by mistake, write to us.

To stop abuse we use your IP address for a moment to limit how many installations it can register. We keep only a scrambled value of it, deleted the next day. Our hosting company, **Cloudflare, Inc.** (United States), processes IP addresses and technical request data to run and protect the service.

## 6. Other features that use the network

- **Google Drive backup (optional):** copies your meetings to your own Drive, limited to files the app created and its hidden app folder (scopes drive.file and drive.appdata). We cannot see your Drive.
- **Android's own backup:** if backup is on in your phone's settings, Android copies the app's data, which can include meetings and recordings, to your Google account, up to 25 MB, and to a new phone when you move to one. The installation key is left out. Google stores this copy under your account and we cannot see it. You can turn it off, or delete the copy, in your phone's backup settings.
- **Live translation (optional, off until you turn it on):** the app asks once before your first recording, and you can change your answer at any time. Google ML Kit, a part of the app made by Google, translates on your device. What is said and its translation are not sent to Google. ML Kit does send Google technical data for diagnostics and usage analytics: device maker, model and Android version, app name and version, an identifier of this installation, speed, size of the input and output, errors, the source and target languages, and the languages it recognised. Google processes it under its own privacy policy: https://policies.google.com/privacy. We do not receive it. Details: https://developers.google.com/ml-kit/android-data-disclosure
- **Google Play Integrity:** when the app first contacts our server and about once a week after that, it asks Google Play to confirm that the app is the original and the device is genuine. Google receives a random number and technical data about the app and device, and gives our server only the result. We store only the time of the last successful check with your installation number. Details: https://developer.android.com/google/play/integrity/terms
- **Calendar (optional):** the app reads events on your device to show them in the meeting calendar, name a meeting and list its attendees. The title and invitees are included in the text of section 4 when you make a report.
- **Downloads:** speech language packs, and the model that tells speakers apart, are downloaded from GitHub and translation languages from Google. When you make a PDF, the fonts it needs are downloaded from Google Fonts; the content of the PDF is not sent. Each receives your IP address and standard request data.
- **Google user data:** Meet Note's use and transfer of information received from Google APIs adheres to the Google API Services User Data Policy, including the Limited Use requirements (https://developers.google.com/terms/api-services-user-data-policy). It is not used for advertising, not sold and not used to train AI models.
- **Reports with another AI app (optional):** you can send a meeting to an AI app on your phone, such as ChatGPT, Claude or Gemini. Only when you tap "Send to AI" the app you chose receives the transcript, the meeting details (title, participants, agenda and notes), the entries of "My context" and the instructions for the report. If you tick "Always open this app, don't ask again", later meetings go to the same app each time you tap the button; you can change this next to the button or in Settings. The instructions, not the transcript, are also copied to your clipboard. This does not go through our server and we do not receive it. The company behind that app handles it under its own terms and privacy policy, and may use it to train its models unless you turn that off there. Make sure the people you recorded agreed to this. To list the apps, Meet Note checks on your device which of a few known AI apps are installed; the result stays on the device.
- **Sharing and bug reports:** go only to the app or person you choose, when you choose. A bug report contains no audio, transcript or meeting title unless you add them.

## 7. Permissions

- **Microphone:** to record meetings and, with a paid plan, to have them transcribed online while you record.
- **Screen / system audio capture:** only when you choose to record the sound playing on the device.
- **Calendar:** read-only, as above.
- **Notifications and foreground service:** to keep recording, to tell you when results are ready and, unless you turn it off, to remind you when a regular meeting time passes or after a long break. The app works out these reminders on your device from the dates of your recordings and sends nothing about them to us.
- **Exact alarms (optional):** to remind you on time of a meeting you scheduled. Reminders are planned on your device. Without this permission they can come a few minutes late. The app never starts a recording by itself.
- **Google Play billing:** to buy and restore a subscription, and to buy extra AI minutes.

## 8. Legal bases (where the GDPR or similar laws apply)

- Providing online transcription, the AI features and your subscription: performing our contract with you.
- Statistics about subscribers: our legitimate interest in understanding how the app is used and improving it. You may object by writing to us.
- Technical data that Google ML Kit sends when you use live translation: your choice to turn live translation on, and our legitimate interest in offering translation that keeps what is said on your device.
- Preventing abuse, controlling cost and acting on reports of AI content: our legitimate interest in keeping the service running and safe.
- Anonymous usage counts, corrected words and ratings: your consent, which you can withdraw in Settings at any time without any disadvantage. Withdrawing deletes the corrected words you sent; a correction we already accepted for all users stays, without any link to you.
- Suggestions you send us: our legitimate interest in improving the app.
- Records of sales: legal obligations.

For the people recorded in your meetings, you choose the legal basis.

## 9. Transfers to other countries

We are in Vietnam, and Soniox, Anthropic, Cloudflare and Google are based in the United States, so data in sections 4 to 6 may be processed outside your country. Where the law requires, transfers rely on safeguards such as the European Commission's standard contractual clauses.

If you use the app in Vietnam, online transcription and the AI features therefore send personal data abroad. The Law on Personal Data Protection No. 91/2025/QH15 and Decree 356/2025/ND-CP apply to this. If you do not want it, use only the features that run on your device (section 4).

## 10. How long data is kept

- On your device: until you delete it, your automatic deletion removes it, or you uninstall the app.
- Meeting counters and connections to online transcription on our server: 90 days. Sound and text of live transcription: not kept by us, and not stored by Soniox. Installation records: 13 months after the last use.
- Reports of AI content: 180 days.
- Corrected words you shared: until you turn sharing off, at most 365 days. Suggestions: 365 days.
- Subscription and extra-minutes records: while the subscription runs and as long as tax and accounting law requires.
- Statistics about subscribers (counts of groups, without any installation or purchase number): no fixed limit.
- Messages you send us: as long as needed to answer, at most 2 years.

## 11. Deleting your data

In the app, open Settings, then "Plan & AI minutes", then "Delete my data on the server". This removes the installation record, the list of counted meetings and online connections, and the corrected words you shared at once, and turns that sharing off. Connections to online transcription whose length Soniox has not confirmed yet are kept without the installation number, with the count of their meeting, until it is confirmed, at most three days, so that used minutes are counted. To remove only the corrected words, turn sharing off under "Help improve Meet Note". Subscription records and their usage totals, which we must keep, are not removed, and the subscription itself is cancelled in Google Play. Reports of AI content and suggestions are not linked to your installation, so this does not remove them; to have one deleted sooner, write to us with its number. If you no longer have the app, write to info@wtemple.app; without the app we may be unable to find your record, because it carries no name.

## 12. Your rights

Depending on where you live (for example the EU/EEA and UK under the GDPR, Japan under the APPI, California under the CCPA/CPRA), you may have the right to access, correct, delete or export your data, to object to or restrict processing, to withdraw consent, and to complain to a data protection authority. We do not sell or share personal information for advertising. Most data is on your device, where you can do this yourself. For the rest, contact us.

In Vietnam, you have the rights set out in the Law on Personal Data Protection No. 91/2025/QH15: to know, to agree or withdraw consent, to see and correct, to ask for a copy, deletion or restriction, to object, to complain, sue and claim damages, and to ask for protection. Write to info@wtemple.app. We answer within 2 working days and carry out the request within the time Decree 356/2025/ND-CP sets. You may also complain to the personal data protection authority of the Ministry of Public Security.

People who were recorded should contact the person who recorded them.

## 13. Security

Connections use HTTPS. The installation key is kept in the device's encrypted storage and never put in backups or bug reports. No system is perfectly secure. Protect your device with a screen lock: anyone who can unlock it can open your meetings.

## 14. Children

Meet Note is a work tool and is not directed at children. You must be at least 16, or have the consent of a parent or guardian where the law of your country requires it. We do not knowingly collect children's data.

## 15. Changes

When this policy changes in a way that matters, we change its version number and the app asks you to read and accept it again.

## 16. Contact

**GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD)**

Address: 18th Floor, CEO Tower, Lot HH2-1, Me Tri Ha Urban Area, Pham Hung Street, Tu Liem Ward, Hanoi, Vietnam

Email: info@wtemple.app
