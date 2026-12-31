# Meet Note server (commercial edition)

Holds the AI key and the speech key, checks Google Play subscriptions, counts AI minutes and gives T-HUB its numbers. Cloudflare Worker + D1. It stores no name, email or IP address, and no meeting text except what a customer puts in a report of bad AI content or a suggestion, and single words they corrected if they agreed to share them.

**Status: built and tested on a local simulator. Not deployed. No real Claude or Google Play request has been made yet.** Cloudflare is a proposal; the Owner has set the prices but not chosen the vendor.

```
npm ci
npm run check   # types
npm test        # tests on a local D1
npm run build   # bundles without deploying
```

## Turning it on (Owner)

Each step creates an account, spends money or publishes, so none is done by AI.

1. **Claude key.** In the Claude Console create a workspace "Meet Note", set a monthly spend limit, and create a key. Reports use Claude Sonnet 5.6 by default. Claude Opus 5.6, if chosen in T-HUB, needs 30-day data retention; the privacy policy allows for it.
2. **Cloudflare.** `npx wrangler login`, then `npx wrangler d1 create meetnote`, put the id in `wrangler.toml`, then `npx wrangler d1 migrations apply meetnote --remote`.
3. **Secrets** (typed at the prompt, never in a file):

   | `npx wrangler secret put …` | What it is |
   |---|---|
   | `ANTHROPIC_API_KEY` | key of step 1 |
   | `SONIOX_API_KEY` | key for online transcription, see below |
   | `HUB_OWNER_TOKEN` | long random text; the Owner's key for T-HUB |
   | `HUB_AUTO_TOKEN` | another one; may only read, lower limits and switch off |
   | `GOOGLE_SERVICE_ACCOUNT` | JSON key of step 5 |
   | `RTDN_SECRET` | another random text, used in step 6 |

4. **Deploy** with `npm run deploy` (it stops while the seller's details are missing from the terms), then add the custom domain `meetnote.wtemple.app` to the Worker. The app is built with `--dart-define=MEETNOTE_API=https://…`; that address is the default. This also publishes the legal pages in `public/`, so have a lawyer read them first.
5. **Google Play.** Create the app `com.gsslabs.meetnote`; subscriptions `meetnote_plus` (shown as Plus) and `meetnote_pro` (shown as Premium), each with base plans `monthly` and `yearly` and a 7-day free-trial offer on each; the Owner sets the prices (see "Launch price" for the offers of the first year); one-time products `meetnote_minutes_60` (USD 1.49), `meetnote_minutes_120` (USD 2.79) and `meetnote_minutes_300` (USD 5.99), multi-quantity off; and the one-time product `meetnote_plus_3y`, see "Plus for three years". Create a service account in Google Cloud, enable the Google Play Android Developer API, and give it "View financial data" and "Manage orders and subscriptions" for this app only.
6. **Play notifications.** Choose notifications for subscriptions, voided purchases and all one-time products: a refund of extra minutes is known only from there. Create a Pub/Sub topic with a push subscription to `https://…/v1/rtdn?key=<RTDN_SECRET>` and enter the topic under Monetization setup. Without it, renewals and cancellations are noticed when the app next asks. Either way Play is asked about a plan in use once a day, and every night for what was refunded (`refund_still_active` in the metrics: one payment went back and Play left the plan running).
7. **Try it** with a Play license tester on internal testing: buy, cancel, restore, let the card fail.

Until step 1 is done, AI requests answer `ai_not_configured`; recording and transcription in the app are not affected.

### Online transcription (Soniox)

1. In the Soniox Console (https://console.soniox.com) make a project, choose its region, set a monthly limit, and create an API key. It must be allowed to create temporary keys, use real-time transcription and read the usage logs.
2. In `server/`, run `npx wrangler secret put SONIOX_API_KEY` and paste the key at the prompt. It goes nowhere else: not into the app, a file or a commit.
3. For a region other than the United States set `SONIOX_REGION` in `wrangler.toml` to `eu`, `jp` or `in`, correct the privacy policy (sections 4 and 9), and deploy again.
4. Apply the migrations again if the database is older than `0003_listen.sql`.
5. Check: `health.speech_key` in `GET /v1/hub/metrics` is true. Record a minute with a tester's subscription and look for the live text, then for the row in the usage log of Soniox.

Without the key `POST /v1/listen` answers `listen_not_configured`, `/v1/me` says that online transcription is off, and every plan transcribes on the device.

`src/listen.ts`: the app asks for a key per connection (`POST /v1/listen`), sends the sound straight to Soniox with it, and reports the length every five minutes and at the end (`POST /v1/listen/tick`). Soniox closes a connection by itself after the time granted. A nightly run compares the lengths with the usage log and corrects the minutes. A meeting keeps the plan it began with, and its minutes are counted once, with those of its report.

## The plans

| | Free | Plus (`meetnote_plus`, plan `plus`) | Premium (`meetnote_pro`, plan `pro`) |
|---|---|---|---|
| On the device: recording, transcript, live translation | yes | yes | yes |
| Online transcription and speaker labels while recording | no | yes | yes, the same |
| Online two-language translation while recording | no | no, on the device | yes |
| Report | no | summary, decisions, to-dos, customer details | also the analysis report, logic check and timeline |
| Written by | - | `model_mix` always | `model_report`, with `model_mix` when `report_mix` is on |
| Notes while recording | no | no | yes |

The server refuses the parts in `PRO_PARTS` to Plus with `premium_required`. While `meetnote_plus` does not exist in Play, the app shows Free and Premium only. A Plus customer with a running, paid plan can go up to Premium in the app: Play charges the full price at once and adds the time left on Plus to the new plan.

### Plus for three years

Google Play has no subscription longer than a year, so this is the one-time product `meetnote_plus_3y` ("Plus for 3 years"), bought once and never renewed. Create it in Play Console with one purchase option of the type *Buy*, multi-quantity off, the price the Owner set, and **Vietnam as its only country**: there is no price for others yet. The app shows it next to "Monthly" and "Yearly" as soon as Play sells it, to customers without a running plan. `term_sales_enabled` stops new sales; plans already bought go on.

The server (`TERMS` in `src/config.ts`) keeps it as a purchase that ends three calendar years after the payment, with the minutes of Plus each month. It acknowledges the purchase but does not consume it, so that "Restore purchase" finds it on another phone; once the time is over it consumes it, and the customer can buy again. A refund ends it. Play cannot turn it into a subscription, so its owner cannot go up to Premium before it ends; the app says so before the purchase.

### Launch price

The first year costs less, and the app says before the purchase what each later year or month costs. In Play Console, next to the free-trial offer, give each base plan an offer with the phases *free trial 7 days, then introductory price*: 12 payments of one month on `monthly`, one payment of one year on `yearly`. Add one with the introductory price alone for customers who go up from Plus: they get no second trial. The base plan has the official price. Offers of another shape are not shown.

Two settings start and end it: `launch_until` (a moment in ms) and `launch_customers` (subscriptions sold in all, without test purchases), whichever comes first. Both start at 0, which means no launch price. The app uses the introductory offers only while the server says so, so the price ends by itself, on the day the screen names. Then deactivate the offers in Play Console too. Customers who subscribed before keep their first year.

Announce only an end that will be kept: do not move the date or the number once it is shown, and charge the official price afterwards. Google asks for the price after the offer, its length and how to cancel before the purchase: https://support.google.com/googleplay/android-developer/answer/9900533

## Limits that protect the money

All are settings, changed without a new app version (`src/config.ts` has the starting values, which are proposals):

| Setting | Start | Stops |
|---|---|---|
| `trial_minutes` / `trial_cost_usd` | 120 in all / $2 | one subscriber in the 7-day free trial |
| `plus_minutes` / `plus_cost_usd` | 600 a month / $1 | one Plus subscriber |
| `pro_minutes` / `pro_cost_usd` | 600 a month / $3 | one Premium subscriber |
| `pack_cost_per_hour_usd` | $0.60 | one pack of extra minutes, as bought: $0.60, $1.20 or $3 for 60, 120 or 300 minutes |
| `daily_trial_cost_usd` | $5 | everyone in the free trial together, per day |
| `daily_cost_usd` | $20 | everyone together, per day |
| `listen_over_minutes` | 60 | online transcription of a meeting whose minutes ran out, before the device takes over; taken off the next period (`src/debt.ts`) |
| `listen_again_times` | 1 | how often a part the device transcribed can be redone online |
| `listen_session_minutes` | 30 | the longest single connection; the app opens the next one by itself |
| `listen_unproven_minutes` | 240 | one subscription (in the trial: `trial_minutes`): connections the speech service's log has not confirmed. Past it the log is read at once, and no key is given while it still does not explain them |
| `daily_trial_listen_cost_usd` | $5 | online transcription for everyone in the free trial together, per day |
| `device_links` | 10 in 30 days | putting one subscription on more installs. Five have it at a time, one at a time transcribes online |
| `daily_listen_cost_usd` | see `src/config.ts` | online transcription for everyone together, per day |
| `listen_enabled` | on | off: every plan transcribes on the device |
| `register_per_ip` | 10 a day | mass registration |

Without a subscription there is no AI (`subscription_required`), so reinstalling gives nothing. Google Play grants the trial once per Google account. A trial whose first payment fails keeps the trial limits in the grace period.

A pack of extra minutes keeps the limits it was bought with, is used after the month's own minutes and ends after 180 days. The server adds it once per Play purchase and then consumes the purchase, so that the customer can buy again. `pack_sales_enabled` stops new sales; packs already bought keep working. It starts **off**. The sizes are in `PACKS` (`src/config.ts`), because the products in Play name them; the server goes by the product Play confirms, not the one the app sends.

A full trial may cost about $1.2, so $5 a day covers about 4 of them on the same day. Raise it before promoting the app.

The parts of a report read the transcript from Claude's cache, which works only while they send the same system prompt, the same transcript and no schema of their own. `ai_tokens.cache_read` in the metrics must be well above `ai_tokens.cache_write`; if it is near zero, the cache is broken and each report costs almost twice as much.

### Two models in one report (`report_mix`, off)

With `report_mix` on, `model_report` (Sonnet) writes the analysis report (part `exec`) and the summary, and `model_mix` (Haiku) writes the rest at the same time: customer details, reasoning, timeline, names and the notes made while recording. The app checks Haiku's quotes and numbers and asks the main model once to write a part again when one does not hold. Only the Owner's key may switch it, on or off. Leave it off until the Owner has compared both ways with `compare/` (below) and found the reports no worse.

`ai_part.<part>.<model>.<n | input | write | read | output | cost_micros>` in the metrics tells what each part costs. `<part>_redo` counts the parts that were written again.

### A report in two languages (`report_translate`, off)

The app offers Vietnamese + Japanese. With the switch off `model_report` writes both, which is planned at $0.80 to $0.95 a meeting hour instead of $0.57, so $3 covers about 190 to 225 minutes. With it on, `model_report` writes the language of the meeting (or Vietnamese) and `model_mix` (Haiku) translates the finished texts, for about $0.01 to $0.02 more an hour. Only texts go along, never the transcript. A text whose figures changed on the way is translated again by `model_report`; without any translation the report stays in one language. The minutes counted do not change. Only the Owner's key may switch it. Leave it off until the translation has been compared: `SWITCH=report_translate REPORT_LANG=both server/compare/run.sh`.

To compare, with a Claude key in the environment:

```sh
ANTHROPIC_API_KEY=... REPORT_LANG=vi server/compare/run.sh
```

It runs this server on the computer with a pretend subscription and has the app's own code write the report of each meeting in `compare/meetings/` twice, with the switch off and on. Two files come out in `compare/out/`: `compare.html` shows the reports side by side as A and B, drawn by lot, and `answer-key.md` tells which is which, with the measured cost, waiting time, parts written again and what the app's check found. Read the key after choosing. The four meetings are made up, about 85 minutes in all, one of them an hour long; the planned costs put a run at about 1.2 USD. `FAKE=1` tries the tools without a key; its costs and reports mean nothing.

`daily_cost_usd` also stops paying customers. Raise it as subscribers grow: at $3 each a month, $20 a day covers about 200 heavy subscribers.

**Before sales open:** 600 minutes must fit in $3 for Premium, so a meeting hour may cost at most $0.30. The estimate is $0.57 with one model (about 315 minutes) and $0.27 with `report_mix`, which leaves little room for questions and reports written again. Measure both with `compare/`, then switch `report_mix` on if the Owner finds the reports no worse. If not, the Owner decides again on the minutes or the limit: the app and the store may not promise 600 minutes that the limit cuts short. Packs have their own limit, kept apart from this one: switch `pack_sales_enabled` on (Owner key only) once a measured hour costs at most $0.60, or bought minutes would stop early.

## What stays on the server

- **The instructions for the AI.** The app names one (`⟦exec ["Vietnamese"]⟧`) and `src/prompts.ts` puts in the text from `src/prompts.json`. That file is written from `lib/services/prompt_book.dart`, which the commercial app is built without; `tool/check_bundle.py` checks each bundle. A request may only name known instructions, so the gateway is of no use for anything else. An answer that starts copying them is cut off (`ai_requests.withheld` in the metrics).
- **Model, tokens and cost.** `src/stream.ts` passes on the text and how it ended, nothing else. Errors say no more than the app needs.

## Keeping machines out

- `src/guard.ts` answers AI and scraping bots that give their name with 403 and the rules (`public/ai.txt`). They may read `robots.txt`, `ai.txt`, the terms, the privacy policy and `/.well-known/tdmrep.json`. Search engines, Google Play and assistive technology are let in. `tool/legal_pages.py` writes these files; keep its list and the one in `guard.ts` in step.
- An account that asks faster than a person can is paused for a while. Set your own values with `npx wrangler secret put GUARD_LIMITS` (JSON with `per_minute` and `pause_minutes`) and write them nowhere else. `paused` in the metrics counts the pauses.
- **`POST /v1/hub/block`** (Owner key only) with `{"code": "1A2B-3C4D", "hours": 24}` pauses the install whose code is on a leaked picture, and its subscription; `hours: 0` ends it. The app shows the code on the plan page and in About, never in anything a customer exports.
- **Real app only** (`APP_CHECK` in `wrangler.toml`, starts `off`). In Play Console link the Google Cloud project of the service account under Play Integrity API. Set `watch`, look at `app_check.*` in the metrics for some days, and set `on` when nearly all are `ok`. Copies installed from an APK then get no key, testers' too. The app shows its proof again about once a week (`POST /v1/check`); with `on`, AI and online transcription wait for it. The free quota is 10,000 checks a day.
- In the Cloudflare dashboard, also turn on blocking of AI bots and a rate limit for the domain: they stop much of the traffic before it reaches this server.

None of this stops a person who photographs the screen and shows it to an AI, or a bot that pretends to be a browser and stays slow. What must stay secret must not be sent to the app at all.

## T-HUB contract

All calls send `Authorization: Bearer <HUB_OWNER_TOKEN or HUB_AUTO_TOKEN>`. T-HUB calls this server from its own backend, so the key never reaches a browser.

**`GET /v1/hub/metrics?from=YYYY-MM-DD&to=YYYY-MM-DD`** (default: last 30 days, UTC)

```json
{
  "gic_version": 1, "app_code": "A001", "generated_at": "…", "from": "…", "to": "…",
  "days": {"2027-01-10": {"gss_core_action.meeting_processed": 12}},
  "subscriptions": [{"state": "active", "trial": 0, "auto_renew": 1, "n": 40}],
  "renewing": [{"period": "monthly", "currency": "USD", "n": 30, "price_micros": 299700000}],
  "habits": [{"day": "2027-03-14", "start_week": "2027-01-04", "plan": "monthly", "country": "*", "habit": "steady", "n": 14}],
  "today": {"ai_cost_usd": 3.2, "ai_cost_cap_usd": 20, "listen_cost_usd": 0, "listen_cost_cap_usd": 0},
  "health": {"ai_key": true, "speech_key": true, "play_access": true, "play_notifications": true},
  "settings": {"ai_enabled": true}
}
```

- `days` holds daily totals named as in gss-core `events.yaml`, plus the server's own counters. App events cover only users who turned on "Share anonymous usage counts", so read them as a share, not as all users.
- `pack_bought.<product>` and `pack_refunded.<product>` in `days` count packs of each size, without test purchases; `ai_minutes.pack` the minutes used from them.
- `renewing` is list price before Google's fee and tax. Money received comes from the Play financial reports.
- `habits` counts subscribers, trial included, by the week they started (its Monday), plan, billing country and habit. It is worked out every night, and each week keeps only its latest night. The first match wins:

  | `habit` | Who |
  |---|---|
  | `gone` | cancelled, or no meeting for more than 60 days |
  | `new` | started at most 7 days ago |
  | `cooling` | no meeting for more than 14 days and for more than twice their own usual pause |
  | `steady` | a meeting in at least 3 of the last 4 weeks |
  | `light` | everybody else |

  The thresholds are proposals. "Meeting" means one processed with AI: somebody who only records and transcribes looks silent.
- No `habits` row has fewer than 10 people. Smaller groups are joined before anything is stored, giving up the country first, then the plan, the week (a month as `2027-01`, then all) and last the habit. `*` means "the others put together", not a total: each person is in exactly one row, so add rows up for totals. With fewer than 10 subscribers in all there are no rows.
- The start of the trial, the first payment, the cancellation (date, by whom, Google Play's survey choice) and the country are kept per subscription in `purchases` and are not sent to T-HUB. A failed payment is `cancel_by = 'system'`.

**`PATCH /v1/hub/settings`** with any of the settings, for example `{"ai_trial_enabled": false}`; answers the full settings. With the automation key a number may only go down and a switch only off; anything else answers 403 `owner_only`. This is the one-way rule of T-HUB.

**`GET /v1/hub/reports`** (Owner key only): the last 200 reports of AI content: id, day, reason (`offensive`, `wrong`, `privacy`, `other`), place (`report`, `answer`), the customer's note and the text they chose to include. They are not linked to an install and are deleted after 180 days. To delete one sooner, when a customer quotes its id: `npx wrangler d1 execute meetnote --remote --command "DELETE FROM reports WHERE id='…'"`. Daily totals are in the metrics as `ai_reports.<reason>`. Google Play expects these reports to be read and used to improve the prompts and filters.

**`GET /v1/hub/improve`** (Owner key only): what customers sent to improve the app (`src/improve.ts`).

- `proposed`: words that at least 3 people corrected the same way (`lang`, `wrong`, `right`, `people`) and nobody decided on yet. Rarer ones are not shown, because they may be a name or a secret of one meeting. The 3 is a proposal. With few customers this list stays empty.
- `decided`: the pairs accepted (`active` 1) or turned down (0).
- `ideas`: the last 200 suggestions, not linked to an install, deleted after 365 days. To delete one sooner: `npx wrangler d1 execute meetnote --remote --command "DELETE FROM ideas WHERE id='…'"`.

**`PATCH /v1/hub/words`** (Owner key only) with `{"lang": "vi", "wrong": "hộp đồng", "right": "hợp đồng", "active": true}` accepts a correction: within a day every app applies it to new transcripts in that language, after which the user's own corrections come. `false` turns it down or takes it back. Accept only pairs where the wrong form is never right by itself: it is replaced everywhere. Ratings of transcripts are in the metrics as `transcript_rating.<lang>.<result>`.

This corrects words; it does not train a speech model. That would need recordings, which the app does not collect.

**`GET /v1/hub/audit`**: the last 200 changes: when, which key (owner or auto), old and new value.

Suggested T-HUB alarms: `today.ai_cost_usd` above 80% of the cap; any `health` value false; `in_grace_period` or `on_hold` above 5% of subscribers; any new `ai_reports.offensive`.
