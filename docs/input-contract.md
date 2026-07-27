# The Input Contract: Source Tables for Any ESP

The published feature-build SQL does not read your ESP's API. It reads a small set of generic tables - the input contract - that you fill from whatever platform you use. Any ESP that gives you API or export access to your own event data can populate this contract; nothing in it is specific to one vendor. Map your data into these shapes once, and everything downstream - the [feature dictionary](features.md), the training recipe, the [playbook](playbook.md) - runs unchanged.

Five tables are required. Two are optional and unlock the optional feature tiers.

| Table | Required? | Grain | Powers |
|-------|-----------|-------|--------|
| `subscribers` | Yes | one row per subscriber | Profile features, tenure, eligibility |
| `sends` | Yes | one row per delivered email | Send-fatigue features, rate denominators, eligibility |
| `opens` | Yes | one row per open event | Open-engagement features |
| `clicks` | Yes | one row per click event | Click-engagement features, RFV score |
| `unsubscribes` | Yes | one row per unsubscribe, **with timestamp** | Training labels |
| `site_visits` | Optional | one row per site visit | Site-behavior tier, RFV score enrichment |
| `placement_events` | Optional | one row per placement measurement | AudiencePoint tier |

Two rules apply across every table:

- **One consistent subscriber identity.** `subscriber_id` must mean the same thing in every table - the email address itself works fine, as does any stable internal id, but it must join cleanly across all seven tables.
- **Event-level rows with timestamps.** Every feature is computed as of a snapshot date, which means the build must be able to ask "what had happened *by then*?" Aggregates ("total opens: 47") and current-state flags cannot answer that question; timestamped events can.

## Table definitions

### `subscribers` (required)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | The join key used by every other table. |
| `subscribed_at` | timestamp | When the subscriber joined the list. Powers `subscriber_tenure_days`. |
| `acquisition_source` | string | How the subscriber was acquired, in your own taxonomy (organic signup, co-registration, paid, event, ...). Keep the taxonomy coarse and stable. |
| `email_domain_category` | string | Mailbox provider class (major consumer webmail, corporate, education, other). Derive it from the address domain with a simple mapping - the training recipe includes one. |
| `dma` | string | Market or region (for US lists, the Designated Market Area). Any consistent geography your list carries. |
| `audiencepoint_engagement_score` | numeric, optional | AudiencePoint's cross-platform engagement score (0-5), if you subscribe. Feeds the optional AudiencePoint tier; omit the column otherwise. |

### `sends` (required)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `campaign_id` | string, recommended | Useful for deduplication and joins; not consumed by any feature directly. |
| `sent_at` | timestamp | One row per email actually delivered to this subscriber. |

### `opens` (required)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `campaign_id` | string, recommended | |
| `opened_at` | timestamp | One row per open event. Remember the caveat in the feature dictionary: opens are inflated for privacy-proxying mail clients. Capture them anyway; the model weights them accordingly. |

### `clicks` (required)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `campaign_id` | string, recommended | |
| `clicked_at` | timestamp | One row per link-click event. |

### `unsubscribes` (required - and read this one twice)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `unsubscribed_at` | timestamp | When the unsubscribe happened. |

**The timestamp is the whole point.** The training label is `unsubscribed_in_30d` - did this subscriber unsubscribe within 30 days *of the snapshot date* - and answering that requires knowing *when* each unsubscribe occurred, not merely who is currently unsubscribed. A current-status flag ("this address is unsubscribed") cannot build labels: it cannot tell you whether the unsubscribe fell inside any given 30-day window. If your ESP only exposes current status, recovering or capturing unsubscribe timestamps is the first thing to fix - see the cold-start paths below.

### `site_visits` (optional)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `visited_at` | timestamp | One row per site visit by a *known* subscriber. |

The hard part is not the table, it is the identity join: you need site analytics that know which subscriber visited, via an ESP site-tracking script or a first-party join between your web analytics and your list. If you do not have that today, skip this table - the model trains without it, and the measured delta is published in the results section (`docs/results.md`).

### `placement_events` (optional)

| Column | Type | Notes |
|--------|------|-------|
| `subscriber_id` | string | |
| `event_at` | timestamp | When the placement measurement was taken. |
| `placement_state` | string | Where mail landed: inbox, spam, unknown, or not applicable, per the provider's vocabulary. |

Supplied by an [AudiencePoint](https://www.audiencepoint.com/) subscription, alongside the `audiencepoint_engagement_score` column on `subscribers`. Together they power the optional AudiencePoint tier; omit both if you do not subscribe.

## Minimum data footprint

The training protocol is 4 monthly snapshots, each pairing a 90-day feature lookback with a 30-day forward label window. Stack those end to end and the arithmetic sets your history requirement:

- **Roughly 7 months of event-level history.** 90 days of lookback before the earliest snapshot, about 90 days between the first and fourth monthly snapshots, and 30 days of label window after the last one - approximately 210 days of continuous sends, opens, clicks, and unsubscribe events.
- **Unsubscribe timestamps across that whole span**, for the reason above. This is the requirement most likely to bite, because many teams discover their historical unsubscribes survive only as a current-status flag.
- **On the order of 1,000 or more positive labels** (unsubscribes falling inside a snapshot's 30-day label window) summed across all snapshots. Logistic regression is forgiving, but a stable, gate-passing fit needs positives in the thousands, not the dozens. Your positive count is roughly `list size x 30-day unsub rate x number of snapshots` - compute it before you build anything, and if it lands well under 1,000, run more snapshots or wait for more history rather than training on hope.

For honest calibration against our published reference fit: our training set is about 800,000 rows from 4 monthly snapshots of a list of roughly 200,000 scoreable contacts, containing roughly 8,000-16,000 positive labels at a low-single-digit-percent 30-day unsubscribe rate. A smaller list works - the floor is the positive-label count, not the list size.

## Cold-start paths

No 7 months of history? There are two ways in, and they compose.

### Path 1: backfill from your ESP's event APIs

Many ESPs expose historical per-subscriber campaign activity - who was sent, who opened, who clicked, with timestamps - going back well past 7 months. If yours does, the contract can be filled retroactively and you can train immediately. Check the unsubscribe side with extra suspicion: event-level send/open/click history is commonly available, while unsubscribe *timestamps* are the piece most often missing or only partially recoverable. A partial backfill still helps - see the degraded mode below.

### Path 2: collect forward

If history is unrecoverable, start capturing events now and train later. From a standing start, the first trainable snapshot arrives once you have 90 days of lookback plus a 30-day label window - about 4 months in - and a second snapshot a month later completes a minimal multi-snapshot set at roughly the 5-month mark.

**Start capturing now - the checklist:**

- [ ] **Sends** - per-delivery events with timestamps, flowing into `sends` continuously.
- [ ] **Opens and clicks** - per-event with timestamps.
- [ ] **Unsubscribe timestamps** - wire the webhook or export *today*; this is the stream that history rarely gives back.
- [ ] **If possible: site identity** - deploy your ESP's site-tracking script or your identity join now, so the site tier is available when you train.
- [ ] **If possible: placement feed** - if you subscribe to AudiencePoint, start landing `placement_events` and the engagement-score column now.

Every month you wait to start capturing is a month added to the far end.

### Degraded mode: fewer or closer snapshots

The 4-monthly-snapshot protocol is the recommendation, not a gate. With less history you can train on fewer snapshots (2 or 3) or space them more tightly (every 2 weeks instead of monthly). The trade is label diversity: monthly spacing across 4 snapshots shows the model the same subscribers at genuinely different fatigue and engagement states, and spreads the labels across more calendar (and seasonal) conditions. Compressed snapshots see narrower variation and more correlated examples, so expect a somewhat weaker and less stable fit - the promotion gates in the training recipe will tell you whether it cleared the bar. Treat degraded mode as a way to start sooner, then widen toward the full protocol as history accrues and retrain monthly like everyone else.

## Worked example: mapping ActiveCampaign

Our production ESP is ActiveCampaign, and this section - the only ESP-specific one in SOOP - shows what a concrete mapping looks like. If you use a different platform, the shape of the exercise is identical: find the event-level exports, find the profile fields, wire the unsubscribe webhook.

| Contract table | ActiveCampaign source |
|----------------|----------------------|
| `subscribers` | Contacts API: the contact's creation date gives `subscribed_at`; a contact field carries your acquisition-source taxonomy; `email_domain_category` derives from the address; a contact field or your own geo lookup fills `dma`. |
| `sends`, `opens`, `clicks` | Campaign activity reports: per-campaign report endpoints list which contacts were sent, opened, and clicked, with timestamps - one API family fills three contract tables. |
| `site_visits` | Site Tracking: ActiveCampaign's site-tracking script attributes page visits to known contacts, and the tracking-event endpoints return them per contact - the identity join comes built in. |
| `unsubscribes` | Webhooks: the unsubscribe webhook fires at the moment of unsubscribe with the contact and timestamp - the collect-forward capture path. For backfill, per-campaign unsubscribe reports recover much of the history. |
| `placement_events` | Not from ActiveCampaign - this table (and the engagement-score column) comes from the AudiencePoint feed. |

A few practical notes from running this mapping in production: the campaign activity endpoints are paginated and rate-limited, so a backfill is an overnight batch job, not a single call; normalize every timestamp to UTC on the way in, because the APIs report in the account's local timezone; and wire the unsubscribe webhook before you need it, since it only captures forward.

---

With the contract filled, continue to the training recipe: the published feature-build SQL reads exactly these tables and produces exactly the 23 features in the [feature dictionary](features.md).
