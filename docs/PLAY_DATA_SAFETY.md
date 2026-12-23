# Google Play "Data safety" form – MeetNote

**The Google Play edition now has its own server and subscription: use [PLAY_STORE_COMMERCIAL.md](PLAY_STORE_COMMERCIAL.md). This file describes the edition with the user's own API keys.**

Draft of 21 December 2026, matching the code on `main` and the `play` flavor (`com.meetnote.play`). Publisher: GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), 18th Floor, CEO Tower, Lot HH2-1, Me Tri Ha Urban Area, Pham Hung Street, Tu Liem Ward, Hanoi, Vietnam · support@wtemple.app. Drafted with AI: the publisher (ideally with a lawyer) should check it before submitting.

The app is released for customers outside Vietnam. All store and console entries are in English; the English legal texts prevail.

**Redo this form** whenever the app adds any of: its own server or user accounts (the commercial edition without user API keys), payments or subscriptions, ads (AdMob), analytics or remote crash reporting (Firebase, Sentry...), or a new AI provider.

Public pages: https://coltdgss.github.io/meetnote/ (privacy: `privacy.html`, terms: `terms.html`; Vietnamese and Japanese translations at `-vi`/`-ja`). Available once GitHub Pages is turned on (see the end). Fallback that always works: https://github.com/coltdgss/meetnote/blob/main/assets/legal/privacy_en.md

## 1. What the app does with data

| Feature | Does data leave the device? |
|---|---|
| Recording; storing meetings, people, voice samples and voice prints | No. Kept in the app's private folder. Voice prints are computed on the device |
| On-device speech recognition (sherpa-onnx language packs) | No. Audio never leaves the device |
| Online transcription (AssemblyAI, Soniox, Gemini), including live transcription while recording | Yes: audio goes straight from the device to the provider the user picked, with the user's own API key, over HTTPS. The developer receives nothing |
| Analysis, summaries, translation, Q&A (Gemini, Claude, OpenAI, OpenRouter) | Yes: transcript, title, meeting-prep notes (attendee names, titles, organisations), calendar event title and invitees, glossary. Sent straight to the provider the user picked. The developer receives nothing |
| Calendar (READ_CALENDAR, read-only) | Event title and invitees may be included in AI requests (above). Sent nowhere else |
| Google Drive backup (off by default) | Yes when on: meetings, transcripts, reports and optionally audio, to the user's own Drive, scopes `drive.file` and `drive.appdata`. The developer cannot see it |
| API keys | Kept in the device's encrypted storage. Sent only to that provider to authenticate. Never in backups or bug reports |
| Language packs and speaker models (GitHub) | Download only; no user data is sent |
| Bug report, file sharing, "Analyse in the Claude/Gemini/ChatGPT app" | The user taps and picks the recipient in the Android share sheet. The app sends nothing on its own |
| Ads, analytics, remote crash reporting, accounts, location, contacts | None |
| Self-update from GitHub, "record during calls" accessibility service, battery-optimisation exemption | Not in the Play edition |

## 2. Suggested answers (conservative)

Google counts data as "collected" when it is transmitted off the device, including to third parties. Transfers to the AI provider the user chose, made on the user's own action, are exempt from "sharing" (user-initiated, reasonably expected), but should still be declared as collected.

- **Does your app collect or share any of the required user data types?** Yes.
- **Is all user data encrypted in transit?** Yes (every connection uses HTTPS).
- **Do you provide a way for users to request that their data is deleted?** Yes. Users delete meetings, people and voice samples in the app; uninstalling removes everything on the device; Drive copies are in the user's own Drive. Anything else: support@wtemple.app.
- **Accounts:** the app has no account creation, so no account-deletion URL is needed.

| Data type (Google Play) | Collected | Shared | Required/Optional | Purpose | Ephemeral |
|---|---|---|---|---|---|
| Audio > Voice or sound recordings | Yes | No | Optional (on-device transcription, Drive off) | App functionality | No (depends on the AI provider; answer "No" to be safe) |
| Files and docs | Yes (Drive backup) | No | Optional | App functionality | No |
| App activity > Other user-generated content (transcripts, notes, reports) | Yes | No | Optional | App functionality | No |
| Personal info > Name (attendee names in meeting prep, sent with AI requests) | Yes | No | Optional | App functionality | No |
| Calendar > Calendar events (event title and invitees sent with AI requests) | Yes | No | Optional | App functionality | No |
| Location, Contacts, Messages, Photos/Videos, Health, Financial, Web browsing, Device IDs, Diagnostics | No | No | – | – | – |

Voice prints (biometric) never leave the device, so they are not in the Data safety form, but the privacy policy describes them.

## 3. Other Play Console declarations

- **Privacy policy URL:** https://coltdgss.github.io/meetnote/privacy.html (English; the page links to the translations).
- **Target audience:** 18+ (the terms allow 16+, but declaring 18+ keeps the app out of the Families programme). Not directed at children.
- **Ads:** "No, my app does not contain ads".
- **Microphone and foreground service types `microphone`, `mediaProjection`, `dataSync`:** attach a short video; recording a meeting the user starts, capturing the sound of an online meeting playing on the device, backup.
- **READ_CALENDAR:** naming the meeting and suggesting attendees.
- **Google OAuth consent screen:** home page, privacy policy URL, justification for `drive.file`, `drive.appdata` (and `calendar.readonly` on Windows). The policy already contains the Limited Use statement.
- **Store listing developer details:** GLOBAL SOLUTION SERVICE COMPANY LIMITED (G-SS CO.,LTD), Hanoi, Vietnam, support@wtemple.app. An organisation developer account needs a D-U-N-S number.
- **Countries:** exclude Vietnam for now if the app is not to be released there.

## 4. Turning on the public pages (once, on GitHub)

GitHub → repository `coltdgss/meetnote` → Settings → Pages → Build and deployment → Source: **GitHub Actions**. After that, `.github/workflows/pages.yml` rebuilds the pages from `assets/legal/*.md` whenever the texts change on `main`.
