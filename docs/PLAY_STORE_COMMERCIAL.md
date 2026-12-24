# Google Play declarations – Meet Note, commercial edition

Draft of 24 December 2026 for `com.gsslabs.meetnote`, matching this code. It replaces `PLAY_DATA_SAFETY.md` for this edition (that file describes an edition without a server). Drafted with AI: the publisher, ideally with a lawyer, checks it before submitting.

## 1. Data safety form

- **Does your app collect or share any of the required user data types?** Yes.
- **Is all user data encrypted in transit?** Yes.
- **Can users request deletion?** Yes: Settings, "Plan & AI minutes", "Delete my data on the server", or info@wtemple.app.
- **Accounts:** the app has no account creation. It registers a random installation key by itself.

| Data type | Collected | Shared | Optional | Purpose | Ephemeral |
|---|---|---|---|---|---|
| App activity > Other user-generated content (transcripts, notes, reports) | Yes | No (service provider) | Yes | App functionality | No: the AI provider may keep it up to 30 days, or longer when flagged |
| App activity > Other user-generated content (a report of AI content: reason, note, AI text the user includes) | Yes | No | Yes | App functionality, fraud prevention, security and compliance | No: 180 days |
| Personal info > Name (participants entered or taken from the calendar) | Yes | No | Yes | App functionality | No |
| Calendar > Calendar events (title, invitees) | Yes | No | Yes | App functionality | No |
| Financial info > Purchase history (subscription status) | Yes | No | Yes | App functionality | No |
| Device or other IDs (random installation number) | Yes | No | No | App functionality, fraud prevention | No |
| App activity > App interactions (anonymous totals) | Yes | No | Yes, off by default | Analytics | No |
| Files and docs, voice recordings (Google Drive backup the user turns on) | Yes | No | Yes | App functionality | No |
| Location, contacts, messages, photos, health, browsing | No | No | – | – | – |

Audio is transcribed on the device and is never sent to our server. The app makes no voice prints and has no guide to recording calls.

"Shared: No" rests on Google's exception for service providers that process data on the developer's behalf (Anthropic, Cloudflare). Accept their data processing terms before submitting.

## 2. Other declarations

- **Privacy policy:** https://meetnote.wtemple.app/privacy.html, once the server is deployed.
- **Ads:** no. **Target audience:** 18 and over.
- **AI-generated content:** the app writes reports and answers questions with AI. Customers report offensive or wrong content without leaving the app: "Report AI content" under every report tab written as text (report, summary, logic), under every answer of Ask, and in the meeting's menu. Google's policy asks for this and expects the reports to be used for filtering and moderation, so somebody reads `GET /v1/hub/reports` regularly. Checked on 24 December 2026: https://support.google.com/googleplay/android-developer/answer/13985936 and https://support.google.com/googleplay/android-developer/answer/14094294. The second page leaves out apps that only summarise documents, but Ask is close to a chatbot, so the button is there.
- **Foreground service** types `microphone`, `mediaProjection`, `dataSync`: attach a short video for each.
- **Countries:** exclude Vietnam.
- **Subscription** `meetnote_pro`: base plan ids must be exactly `monthly` and `yearly`. The app shows only a free trial followed by one price; an introductory price is ignored. AI works only with a subscription, so the listing must say that AI reports need Pro (7-day free trial, up to 120 AI minutes, then the price), and set the trial offer's eligibility to new customers, once per subscription.

## 3. Store text that must be true

- Say "on-device transcription". Do not say "nothing leaves your device" or "works fully offline": reports need our server.
- Say that Pro renews until cancelled.

## 4. Store images to redo before release

The images of 10 December 2026 (Drive folder `04_store`) were made for the edition with the user's own AI key. Checked by eye on 24 December 2026:

| Image | Old logo | Says something untrue of this edition |
|---|---|---|
| Feature graphic | Yes | "stay on your device": reports go through our server |
| Screenshot 2, EN and JA | No | "identified on your phone": the app no longer recognises voices |
| Screenshot 4, EN and JA | No | "No Meet Note server. Your own AI key", voice samples |
| Screenshot 5, EN and JA | Yes, small | No |
| Screenshot 1, EN and JA | No | The director's report tab is missing |
| Screenshot 3, EN and JA | No | No; only its sound wave has the old colours |
| Brand pack | Yes | Its messages: own key, no subscription |

Store icon: `branding/play/icon-full.svg` without rounded corners, 512 x 512; Google Play rounds them itself.
