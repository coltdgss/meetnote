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
| Financial info > Purchase history (subscription status, trial and payment start, cancellation date and survey choice, billing country) | Yes | No | Yes | App functionality, analytics | No |
| Device or other IDs (random installation number) | Yes | No | No | App functionality, fraud prevention | No |
| App activity > App interactions (per meeting processed with AI: scrambled number, length, day) | Yes | No | Yes | App functionality, analytics | No: 90 days |
| App activity > App interactions (anonymous totals) | Yes | No | Yes, off by default | Analytics | No |
| Files and docs, voice recordings (Google Drive backup the user turns on) | Yes | No | Yes | App functionality | No |
| Location, contacts, messages, photos, health, browsing | No | No | – | – | – |

Audio is transcribed on the device and is never sent to our server. The app makes no voice prints and has no guide to recording calls.

Google asks to declare data that carries no name but still belongs to one install or purchase, so the meeting counter and the purchase history are declared for analytics too: the server turns them into counts of how often subscribers use the app. The counts themselves cover at least 10 people. The billing country comes from Google Play, not from the device's position or IP address, so it is listed under purchase history and not as approximate location. The form does not mention this case: have the lawyer confirm it.

"Shared: No" rests on Google's exception for service providers that process data on the developer's behalf (Anthropic, Cloudflare). Accept their data processing terms before submitting.

## 2. Other declarations

- **Privacy policy:** https://meetnote.wtemple.app/privacy.html, once the server is deployed.
- **Ads:** no. **Target audience:** 18 and over.
- **AI-generated content:** the app writes reports and answers questions with AI. Customers report offensive or wrong content without leaving the app: "Report AI content" under every report tab written as text (report, summary, logic), under every answer of Ask, and in the meeting's menu. Google's policy asks for this and expects the reports to be used for filtering and moderation, so somebody reads `GET /v1/hub/reports` regularly. Checked on 24 December 2026: https://support.google.com/googleplay/android-developer/answer/13985936 and https://support.google.com/googleplay/android-developer/answer/14094294. The second page leaves out apps that only summarise documents, but Ask is close to a chatbot, so the button is there.
- **Foreground service** types `microphone`, `mediaProjection`, `dataSync`: attach a short video for each.
- **Countries:** exclude Vietnam.
- **One-time products** `meetnote_minutes_60` ("60 AI minutes", USD 1.49), `meetnote_minutes_120` ("120 AI minutes", USD 2.79) and `meetnote_minutes_300` ("300 AI minutes", USD 5.99), multi-quantity off (the server adds one pack per purchase, whatever the quantity). The app offers them only to paying Pro subscribers, and hides those that do not exist and all of them while `pack_sales_enabled` is off, as it is at first. The listing must say that the app has in-app purchases.
- **Subscription** `meetnote_pro`: base plan ids must be exactly `monthly` and `yearly`. The app shows only a free trial followed by one price; an introductory price is ignored. AI works only with a subscription, so the listing must say that AI reports need Pro (7-day free trial, up to 120 AI minutes, then the price), and set the trial offer's eligibility to new customers, once per subscription.

## 3. Store text that must be true

- Say "on-device transcription". Do not say "nothing leaves your device" or "works fully offline": reports need our server.
- Say that Pro renews until cancelled.
- "450 AI minutes a month" is true only while a meeting hour costs at most $0.40 of AI (limit $3 per customer). Do not open sales before this is measured: see "Before sales open" in `server/README.md`.

## 4. Store images

Redone on 24 December 2026 for this edition, English and Japanese: files `2026-12-24_A001_DES_*_v2.png` in the Drive folder `04_store` (five phone screenshots at 1080 x 1920 and a feature graphic at 1024 x 500 per language, the 512 x 512 store icon, the brand pack). Nothing has been uploaded to Google Play. The `v1` files of 10 December 2026 and their Canva copies describe the edition with the user's own AI key: do not upload them for this edition.

- The screens were rendered from this app's own code with an invented meeting. No phone frame, price, ranking or "free", as Google asks: https://support.google.com/googleplay/android-developer/answer/9866151
- The images of the report and of Ask say that AI needs a Pro subscription.
- Redo an image when its screen changes: 1 report tab, 2 transcript, 3 recording with live text, 4 consent question, 5 Ask.
- The store icon is square; Google Play rounds it.
- Image 3 is `2026-12-26_A001_DES_screenshot-{en,ja}-3_v4.png`: older ones show the row of quick languages, now one button.
- Image 4 is `_v3` (its `_v2` has an older announcement). It shows the sample announcement of this edition (`playAnnouncements`): text made on the device, then sent to an online AI service. The wording is an AI draft for the lawyer to check; redo image 4 if it changes.
