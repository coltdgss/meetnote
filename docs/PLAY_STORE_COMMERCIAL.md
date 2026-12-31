# Google Play declarations – Meet Note, commercial edition

Draft of 26 December 2026 for `com.gsslabs.meetnote`, matching this code. It replaces `PLAY_DATA_SAFETY.md` for this edition (that file describes an edition without a server). Drafted with AI: the publisher, ideally with a lawyer, checks it before submitting.

## 1. Data safety form

- **Does your app collect or share any of the required user data types?** Yes.
- **Is all user data encrypted in transit?** Yes.
- **Can users request deletion?** Yes: Settings, "Plan & AI minutes", "Delete my data on the server", or info@wtemple.app.
- **Accounts:** the app has no account creation. It registers a random installation key by itself.

| Data type | Collected | Shared | Optional | Purpose | Ephemeral |
|---|---|---|---|---|---|
| App activity > Other user-generated content (transcripts, notes, reports) | Yes | No (service provider) | Yes | App functionality | No: the AI provider may keep it up to 30 days, or longer when flagged |
| App activity > Other user-generated content (a report of AI content: reason, note, AI text the user includes) | Yes | No | Yes | App functionality, fraud prevention, security and compliance | No: 180 days |
| Audio > Voice or sound recordings (sound of the meeting, sent to Soniox while recording with a paid plan or its trial) | Yes | No (service provider) | Yes: a paid plan, and a switch in Settings | App functionality | Yes, as Soniox states for real-time use: confirm in the contract |
| Personal info > Name (participants entered or taken from the calendar; the user's name, colleagues and customers in "My context") | Yes | No | Yes | App functionality | No |
| Personal info > Other info (role, field of work and company in "My context"; participants' roles) | Yes | No | Yes | App functionality | No |
| Calendar > Calendar events (title, invitees) | Yes | No | Yes | App functionality | No |
| Financial info > Purchase history (subscription status, trial and payment start, cancellation date and survey choice, billing country) | Yes | No | Yes | App functionality, analytics | No |
| Device or other IDs (random installation number) | Yes | No | No | App functionality, fraud prevention | No |
| App activity > App interactions (per meeting processed with AI: scrambled number, length, day) | Yes | No | Yes | App functionality, analytics | No: 90 days |
| App activity > App interactions (per connection to online transcription: random number, scrambled meeting number, times and lengths) | Yes | No | Yes: only with online transcription | App functionality, fraud prevention | No: 90 days |
| App activity > App interactions (anonymous totals) | Yes | No | Yes, off by default | Analytics | No |
| Device or other IDs (installation identifier of Google ML Kit) | Yes | Lawyer to confirm | Yes: only with live translation | Analytics (diagnostics and usage, by Google) | No |
| Device or other IDs (Google Play Integrity check when the app first registers) | Lawyer to confirm | No | No | Fraud prevention, security | Yes |
| App info and performance > Diagnostics (ML Kit: device model, Android version, speed, input and output size, error codes) | Yes | Lawyer to confirm | Yes: only with live translation | Analytics | No |
| App activity > App interactions (ML Kit: use of the feature, source, target and recognised languages) | Yes | Lawyer to confirm | Yes: only with live translation | Analytics | No |
| Files and docs, voice recordings (Google Drive backup the user turns on) | Yes | No | Yes | App functionality | No |
| App activity > Other user-generated content (words the user corrected, if they turned on sharing) | Yes | No | Yes, off by default | Analytics, app functionality | No: until turned off, at most 365 days |
| App activity > Other user-generated content (a suggestion the user writes) | Yes | No | Yes | App functionality | No: 365 days |
| Location, contacts, messages, photos, health, browsing | No | No | – | – | – |

Audio never reaches our server. On the free plan it is transcribed on the device. With a paid plan or its trial it goes from the device straight to Soniox (`lib/services/managed_listen.dart`) with a key that works once and for a limited time; the real key stays on our server. The app says so on the first screen, in the question before such a recording (skipped when the user already confirmed consent in the meeting's preparation) and in Settings, where it can be switched off. The app keeps no voice prints and recognises nobody. The speakers of one meeting are told apart by Soniox or, on the device, by `lib/services/speaker_turns.dart`, which holds what describes a voice in memory only while it works. There is no guide to recording calls.

Before submitting, for Soniox:

- Accept its data processing terms, and confirm in writing what its pages say: real-time sound and text are not stored, and customer data trains no model. "Ephemeral" and "service provider" in the table rest on this. Pages: https://soniox.com/policies/privacy-policy and https://soniox.com/policies/terms-of-service
- The lawyer confirms whether sound with speakers told apart counts as voice or biometric data in the countries of sale, and whether the consent text (`playAnnouncements`, `playOnlineAnnouncements`) is enough. This covers the device too: comparing voices within one recording, with nothing kept (section 3 of the privacy policy).
- Choose the region of the Soniox project (`SONIOX_REGION` in `server/wrangler.toml`). If it is not the United States, change section 4 and 9 of the privacy policy.

**Sharing to improve the app** (`lib/services/improve.dart`, `server/src/improve.ts`): off until the user turns it on, on the first screen (apart from the terms they must accept) or in Settings. Before sales open, the lawyer confirms:

- Whether the user's consent is enough. A corrected word was spoken by somebody in the meeting who did not agree to this. The app sends single words without names it knows, sentences, audio or the meeting, so that it should not be about a person, but it can miss a name.
- The filings Vietnam's Personal Data Protection Law and Decree 356/2025/ND-CP ask of a company in Vietnam (impact assessment, transfer abroad), and the records of consent: the app keeps the time and version, the server the day and version with each word.
- Audio is not collected for this. Taking it later needs the consent of everybody who can be heard, and in several countries written consent for voice data: new wording, a new policy version and a new `improveTerms`.

Do not collect what an online service produced, not even with consent. Read on 29 December 2026: Soniox (https://soniox.com/policies/terms-of-service, sections 3, 6, 7) and AssemblyAI (https://www.assemblyai.com/legal/terms, section 2.4) forbid training or improving speech or language models with their output, and Anthropic (https://www.anthropic.com/legal/commercial-terms, section D.4) forbids training competing AI models. DeepSeek (https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html, section 4.2) allows it. The app therefore shares only from transcripts made on the device (`sttProvider == 'local'`).

"Send to AI" (`lib/screens/ai_send.dart`): the user picks a report type, taps send and chooses the AI app; the app then opens it with the transcript, meeting details, "My context" and the instructions. Google does not count a transfer that the user starts and reasonably expects as "sharing"; the choice of app says where the text goes before it is sent, and the user may keep that choice ("don't ask again"), after which the bar names the app next to the button. The lawyer confirms this. The manifest names eight AI apps under `<queries>` (no QUERY_ALL_PACKAGES), and which are installed is not sent anywhere, so "Installed apps" stays No. The report types for job interviews and health consultations are left out of this edition.

Android's own backup copies app data (up to 25 MB, without the installation key) to the user's Google account when the user has backup on. The developer has no access to it. The privacy policy says so; the lawyer confirms whether the form needs anything more.

Live translation (Google ML Kit, `Translate.kt`): the text stays on the device, but the library sends Google the data in the three ML Kit rows. Read on 26 December 2026: https://developers.google.com/ml-kit/android-data-disclosure and https://developers.google.com/ml-kit/terms, which makes the developer responsible for telling users. Google says it does not pass this data on. The lawyer confirms two things: whether it also counts as "shared", since Google uses it for its own diagnostics, and whether the EEA and the UK need consent before it is sent. It is off until the user turns it on: the app asks once before the first recording, with two equal buttons and the text about Google's data. The translators are only created once live translation is on; whether the library sends anything before that has not been measured on a phone.

"Check for updates" (`PlayUpdate.kt`, Settings > About): only when the user taps it, and only in a copy that Google Play installed, the app asks Google Play on the phone whether there is a newer version. Nothing goes to our server. Before submitting, check Google's data disclosure for the In-App Updates library (`com.google.android.play:app-update`).

"My context" (`lib/services/my_context.dart`): the weekly suggestions are worked out on the device and send nothing. The entries go to the AI provider through our server with each report, up to 2,000 characters, and are not stored on the server. They can name customers and colleagues who were not in the meeting, so the lawyer confirms the wording in sections 3 and 4 of the privacy policy and whether role and company belong under "Other info".

Google asks to declare data that carries no name but still belongs to one install or purchase, so the meeting counter and the purchase history are declared for analytics too: the server turns them into counts of how often subscribers use the app. The counts themselves cover at least 10 people. The billing country comes from Google Play, not from the device's position or IP address, so it is listed under purchase history and not as approximate location. The form does not mention this case: have the lawyer confirm it.

"Shared: No" rests on Google's exception for service providers that process data on the developer's behalf (Soniox, Anthropic, Cloudflare). Accept their data processing terms before submitting.

## 2. Other declarations

- **Privacy policy:** https://meetnote.wtemple.app/privacy.html, once the server is deployed.
- **Ads:** no. **Target audience:** 18 and over.
- **AI-generated content:** the app writes reports and answers questions with AI. Customers report offensive or wrong content without leaving the app: "Report AI content" under every report tab written as text (report, summary, logic), under every answer of Ask, and in the meeting's menu. Google's policy asks for this and expects the reports to be used for filtering and moderation, so somebody reads `GET /v1/hub/reports` regularly. Checked on 24 December 2026: https://support.google.com/googleplay/android-developer/answer/13985936 and https://support.google.com/googleplay/android-developer/answer/14094294. The second page leaves out apps that only summarise documents, but Ask is close to a chatbot, so the button is there.
- **Foreground service** types `microphone`, `mediaProjection`, `dataSync`: attach a short video for each.
- **Exact alarms:** the app asks for `SCHEDULE_EXACT_ALARM`, which the user grants, for reminders of meetings they scheduled. It does not use `USE_EXACT_ALARM`, the one Google reviews with a declaration. Checked on 26 December 2026: https://support.google.com/googleplay/android-developer/answer/16558241
- **Countries:** Vietnam included (the Owner's decision of 29 December 2026). Turn Vietnam on only when "Before sales open in Vietnam" below is done. For customers there, section 17 of the terms applies and the Vietnamese texts bind us.
- **One-time products** `meetnote_minutes_60` ("60 AI minutes", USD 1.49), `meetnote_minutes_120` ("120 AI minutes", USD 2.79) and `meetnote_minutes_300` ("300 AI minutes", USD 5.99), multi-quantity off (the server adds one pack per purchase, whatever the quantity). The app offers them only to paying subscribers, and hides those that do not exist and all of them while `pack_sales_enabled` is off, as it is at first. The listing must say that the app has in-app purchases.
- **One-time product** `meetnote_plus_3y` ("Plus for 3 years", Vietnam only): see "Plus for three years" in `server/README.md`. The listing must not call it a subscription.
- **Subscriptions** `meetnote_plus` (name it Plus) and `meetnote_pro` (name it Premium): base plan ids must be exactly `monthly` and `yearly`. The app shows a free trial, an introductory price for the first year (12 months on `monthly`, one year on `yearly`) and the price after it; offers of another shape are ignored, and introductory prices are used only while the server has a launch price on ("Launch price" in `server/README.md`). AI works only with a subscription, so the listing must say that AI reports need a paid plan (7-day free trial, up to 120 AI minutes, then the price), and set the trial offer's eligibility to new customers, once per subscription.

## Before sales open in Vietnam

- Fill in `[CẦN ĐIỀN]` and `[TO FILL IN]` in section 17 of `assets/legal/play/terms_{vi,en}.md`, then run `python3 tool/legal_pages.py --play server/public`. `npm run deploy` in `server/` stops while one is left.
- The company completes its filings and the lawyer's check. The Owner keeps that list outside this repository.
- Keep `assets/legal/play/*_vi.md` and `*_en.md` the same, paragraph by paragraph: a test compares them.

## 3. Store text that must be true

- Say "on-device transcription" for the free plan and "online transcription" for the paid plans. Do not say "nothing leaves your device", "audio never leaves your device" or "works fully offline": paid plans send sound to Soniox, and reports need our server.
- Google requires the description to say that translation is powered by Google Translate, with a link (https://docs.cloud.google.com/translate/attribution). Use: "Live translation in this application is powered by Google Translate (https://cloud.google.com/translate)."
- Say "live translation on your phone", free for everyone. Do not say that no data at all goes to Google.
- Say that the monthly and yearly plans renew until cancelled, and that the 3-year plan does not renew.
- Say "online translation" only for Premium. Plus and Free translate on the phone.
- Do not write the launch price or its end into the listing: it cannot end by itself there.
- "600 AI minutes a month" is true only while a meeting hour costs at most $0.30 of AI on Premium (limit $3 per customer) and $0.10 on Plus (limit $1). Do not open sales before this is measured: see "Before sales open" in `server/README.md`.

## 4. Store images

Redone on 24 December 2026 for this edition, English and Japanese: files `2026-12-24_A001_DES_*_v2.png` in the Drive folder `04_store` (five phone screenshots at 1080 x 1920 and a feature graphic at 1024 x 500 per language, the 512 x 512 store icon, the brand pack). Nothing has been uploaded to Google Play. The `v1` files of 10 December 2026 and their Canva copies describe the edition with the user's own AI key: do not upload them for this edition.

- The screens were rendered from this app's own code with an invented meeting. No phone frame, price, ranking or "free", as Google asks: https://support.google.com/googleplay/android-developer/answer/9866151
- The images of the report and of Ask say that AI needs a Pro subscription: redo them, the plans are now called Plus and Premium.
- Redo an image when its screen changes: 1 report tab, 2 transcript, 3 recording with live text, 4 consent question, 5 Ask.
- The store icon is square; Google Play rounds it.
- Image 3 is `2026-12-26_A001_DES_screenshot-{en,ja}-3_v4.png`: older ones show the row of quick languages, now one button.
- The images of the report and the transcript were made before the "Choose type" and "Send to AI" buttons at the bottom of a meeting (26 December 2026): redo them before publishing.
- Image 4 is `2026-12-26_A001_DES_screenshot-{en,ja}-4_v4.png` (older ones promise that the recording is only shared with the attendees). It shows the sample announcement of the free plan (`playAnnouncements`): text made on the device, then sent to an online AI service. With online transcription the app shows `playOnlineAnnouncements`. The wording is an AI draft for the lawyer to check; redo image 4 if it changes.
