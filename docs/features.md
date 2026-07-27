# The Feature Dictionary: 23 Features in Three Tiers

This is the definition of record for every feature the SOOP propensity model consumes. The [methodology](methodology.md) explains why the model exists and the [input contract](input-contract.md) defines the source tables these features are computed from; this document defines each feature precisely - what it measures, why it predicts opt-out, the computation window, and the source data it needs.

The 23 features come in three tiers, and the tiering is the adoption story:

| Tier | Features | Requires | Without it |
|------|----------|----------|------------|
| **Core** | 17 | Your ESP's event data plus basic profile fields - everything in the required tables of the input contract | This tier *is* the model's minimum. It trains and operates on core alone. |
| **Optional: site behavior** | 3 | Site analytics joined to email identity (a way to know *which subscriber* visited) | Model trains and runs without it; the measured performance delta is published in the results section (`docs/results.md`). |
| **Optional: AudiencePoint** | 3 | An [AudiencePoint](https://www.audiencepoint.com/) subscription | Model trains and runs without it; the measured lift is published in the results section and the model card (`data/model-card.md`). |

Every feature is computed **as of a snapshot date** - the scoring date in production, or each monthly snapshot date when building training data. All windows ("last 30 days", "last 90 days") count backward from that date. Feature names below are the canonical public names; they match the columns of the published feature-build SQL and the reference fit's coefficient names one for one.

---

## Core tier (17 features)

### Send fatigue (4)

The workhorse group. Too many emails is the most commonly cited unsubscribe reason, and in our fit these features carry more signal than any engagement feature. They are also what makes auto-rest self-correcting: resting a subscriber drives `sends_7d` and `sends_30d` down and `days_since_last_send` up, so the model's own inputs decay and the score recedes.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `sends_7d` | Emails delivered to the subscriber in the last 7 days. Short-horizon pressure - the "this week was too much" signal. | 7 days | `sends` |
| `sends_30d` | Emails delivered in the last 30 days. The primary fatigue measure, matched to the 30-day label window. | 30 days | `sends` |
| `sends_90d` | Emails delivered in the last 90 days. Baseline exposure; also the denominator context for the eligibility rule (fewer than 3 sends in 90 days means unscoreable). | 90 days | `sends` |
| `days_since_last_send` | Days between the last send and the snapshot date. Rising recency means pressure is already easing - the release half of the feedback loop. | unbounded | `sends` |

### Click engagement (5)

Clicks are the cleanest engagement signal an ESP records: a deliberate act, unaffected by the open-inflation problem described below. This group captures both the level of click engagement and - critically - its *direction*.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `clicks_30d` | Link clicks in the last 30 days. Recent active interest. | 30 days | `clicks` |
| `click_rate_30d` | `clicks_30d / sends_30d`. Clicks normalized by exposure, so a low-volume subscriber is not penalized for receiving less mail. When `sends_30d` is 0 the rate is NULL - missing, not zero - and the model treats it as missing data. | 30 days | `clicks`, `sends` |
| `days_since_last_click` | Days since the most recent click. The single most direct "going quiet" recency signal. | unbounded | `clicks` |
| `click_rate_90d` | `clicks_90d / sends_90d`. The subscriber's longer-run click baseline. | 90 days | `clicks`, `sends` |
| `click_rate_decay` | `click_rate_30d / click_rate_90d`. The trajectory feature: a ratio below 1 is a subscriber clicking less than their own baseline - going quiet *relative to themselves*, which predicts opt-out better than any absolute level. | 30 vs 90 days | `clicks`, `sends` |

### Open engagement (3)

Opens are kept as a supporting signal, with a caveat you should carry into your own implementation: **Apple Mail Privacy Protection (launched September 2021 with iOS 15) auto-fetches email content and fires open pixels regardless of whether the subscriber looked at the message.** For subscribers on Apple Mail - a large share of most consumer lists - opens are inflated to the point of unreliability. The model still uses these features because they retain genuine signal for the rest of the list, but treat them as secondary to clicks. This is also why opens are excluded entirely from the RFV engagement score below.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `opens_30d` | Opens in the last 30 days. Passive attention, where measurable. | 30 days | `opens` |
| `open_rate_30d` | `opens_30d / sends_30d`, NULL when `sends_30d` is 0. | 30 days | `opens`, `sends` |
| `days_since_last_open` | Days since the most recent open. | unbounded | `opens` |

### RFV engagement score (1)

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `rfv_engagement_score` | A 0-5 composite engagement score. Compresses a subscriber's whole engagement posture - how recently, how often, and how much they engage - into one ordinal input, capturing interactions between the raw signals that a linear model would otherwise miss. Low scores mark subscribers whose relationship with the brand has already thinned; for them, fatigue converts to opt-out much faster. | 90 days | `clicks`, `sends`, and `site_visits` where available |

This score is computed from input-contract data, so it belongs to the core tier - the full recipe follows in the next section.

### Subscriber profile (4)

Slow-moving descriptive features. The three categorical ones are encoded automatically by the training method (one weight per level); no manual encoding is needed.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `subscriber_tenure_days` | Days since the subscriber joined the list. Tenure shapes risk at both ends: new subscribers churn at the highest rates, and long-tenured subscribers have demonstrated tolerance for your cadence. | unbounded | `subscribers` |
| `acquisition_source` | Categorical: how the subscriber was acquired (organic signup, co-registration, paid acquisition, event, and so on - your taxonomy). Acquisition channel is one of the strongest lifetime predictors of list behavior; subscribers who sought you out behave differently from subscribers who were acquired. | static | `subscribers` |
| `email_domain_category` | Categorical: the subscriber's mailbox provider class (major consumer webmail, corporate, education, other), derived from the address domain. Provider ecosystems differ in filtering, client behavior, and audience composition. | static | `subscribers` |
| `dma` | Categorical: the subscriber's market or region (for US lists, the Designated Market Area). For a regional publisher this is a relevance proxy - subscribers outside the covered markets opt out at different rates than subscribers the content is actually about. | static | `subscribers` |

---

## The RFV engagement score, in full

`rfv_engagement_score` is a 0-5 engagement score **based on the Financial Times' RFV (Recency, Frequency, Volume) model for publishers**. The FT built RFV to score reader engagement for a subscription news business; the adaptation here applies the same three dimensions to email-audience engagement. The recipe is published in full so any adopter can derive the score from input-contract data alone.

### Signals

Two event streams count as engagement:

- **Email link clicks** - from the `clicks` table.
- **Site visits** - from the optional `site_visits` table, where available. If you have no site-visit data, compute the score from clicks alone; the structure is unchanged.

**Opens are deliberately excluded.** Apple Mail Privacy Protection auto-opens make opens untrustworthy as an engagement signal, and a score built on them would systematically overrate every Apple Mail subscriber. Clicks and visits are both deliberate acts; that is the bar for inclusion.

### Eligibility

A subscriber is scored 1-5 when they are in active sending status and received **3 or more sends in the 90-day window**. Everyone else - brand-new subscribers, unsubscribed or bounced addresses, anyone with too little exposure to judge - receives score 0, meaning *unknown*, not *disengaged*.

### Step 1: time-decayed engagement events

Take every qualifying engagement event (click or site visit) in the 90 days before the snapshot date, and weight it by recency:

| Event age | Weight |
|-----------|--------|
| Last 7 days | 1.0 |
| 8-30 days | 0.8 |
| 31-60 days | 0.5 |
| 61-90 days | 0.25 |
| Older than 90 days | excluded |

### Step 2: the three RFV components

For each eligible subscriber, compute:

| Component | Weight | Definition |
|-----------|--------|------------|
| **Recency** | 40% | Days since the most recent click or site visit - fewer is better. |
| **Frequency** | 30% | Count of *distinct days* with at least one engagement event in the 90-day window. Distinct days, not raw events, so one binge session does not impersonate a habit. |
| **Volume** | 30% | Sum of the time-decayed weights of all engagement events in the window - total engagement mass, tilted toward the recent. |

### Step 3: percentile-rank, compose, and bucket

1. Percentile-rank each component across the full scored population (rank-based, such as SQL's `PERCENT_RANK()`), producing a 0.0-1.0 value per component. Recency is ranked so that more recent is higher.
2. Combine into a weighted composite: `0.4 * recency + 0.3 * frequency + 0.3 * volume`.
3. Percentile-rank the composite itself across the population, then cut into quintiles:

| Score | Composite percentile | Label |
|-------|---------------------|-------|
| **5** | Top 20% | Champion - engages often, recently, and heavily |
| **4** | 60th-80th | Active |
| **3** | 40th-60th | Moderate |
| **2** | 20th-40th | At risk |
| **1** | Bottom 20% | Inactive |
| **0** | not ranked | New, ineligible, or terminal status - unknown, not zero engagement |

Because every step is rank-based, the score is self-calibrating to your list: it needs no thresholds tuned to your absolute click volumes, and it remains comparable across lists of very different sizes and cadences. Note the flip side: like the risk deciles in the [playbook](playbook.md), the tiers are relative - score 5 is your top 20%, whatever that top 20% looks like.

The maximum-score tier (5) is also the population the playbook's VIP-cooling protection applies to.

---

## Optional tier: site behavior (3 features)

**Requires:** site analytics that can be joined to email identity - you need to know *which subscriber* visited, not just that a visit happened. Some ESPs provide this via a site-tracking script; otherwise it takes a first-party identity join between your web analytics and your list.

These features earn their place through independence from sending. Every send-derived feature goes dark for a rested subscriber - no sends, so no opens or clicks. Site visits keep flowing. A rested subscriber who still reads your site is demonstrating the relationship is intact, which keeps their score honest while fatigue decays and accelerates their release. A rested subscriber who has also stopped visiting is telling you something too.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `site_visits_30d` | Site visits in the last 30 days. Recent brand engagement outside the inbox. | 30 days | `site_visits` |
| `site_visits_90d` | Site visits in the last 90 days. The longer-run visiting baseline. | 90 days | `site_visits` |
| `days_since_last_visit` | Days since the most recent site visit. | unbounded | `site_visits` |

The model trains and operates without this tier. Its measured performance delta versus the core set - produced by the published ablation protocol, on identical data and an identical evaluation split - lives in the results section (`docs/results.md`).

## Optional tier: AudiencePoint (3 features)

**Requires:** an [AudiencePoint](https://www.audiencepoint.com/) subscription. AudiencePoint is the data partner in our production stack, and this tier is where partner data shows up in the model: signals measured *outside* your own send stream, which is exactly what your own event data cannot provide.

| Feature | What it measures and why it predicts opt-out | Window | Source data |
|---------|----------------------------------------------|--------|-------------|
| `audiencepoint_engagement_score` | AudiencePoint's cross-platform engagement score (0-5): how actively this subscriber engages with email *across senders*, not just yours. Because it is measured independently of your sends, it separates "disengaged from email generally" (a sunset candidate) from "disengaged from you specifically" (a win-back candidate) - two populations with very different opt-out dynamics. It is also unaffected by the Apple Mail open-inflation problem. | provider-defined | `subscribers` (provider-supplied column) |
| `inbox_placement_state` | Categorical: where this subscriber's mail is currently landing, from the most recent placement event on or before the snapshot date - inbox, spam, unknown, or not applicable, plus explicit levels for an empty value and for no-event-yet. Nothing in your own event stream can see this: a subscriber whose mail slid into spam looks identical to a disengaged one until they resurface angry - or unsubscribe on the way. | point-in-time | `placement_events` |
| `days_since_placement_change` | Days since that most recent placement event. Fresh placement changes are the volatile period; a subscriber with no placement event yet carries a fixed large sentinel value (999) rather than NULL, so "never measured" is its own signal. | unbounded | `placement_events` |

The model trains and operates without this tier. Its measured lift versus the core set is published in the results section (`docs/results.md`) and the model card (`data/model-card.md`), from the same ablation protocol as the site tier - numbers published whichever direction they point.

---

## A note on the published reference fit: k-anonymity bucketing

The reference fit in the model card publishes one coefficient per categorical level, and a coefficient's presence reveals that the level exists in our audience. To keep small subscriber groups from being individually describable, the reference fit applies a **k-anonymity floor**: any level of a categorical feature (`acquisition_source`, `email_domain_category`, `dma`, `inbox_placement_state`) covering fewer distinct subscribers than the floor is bucketed into a single `other` level *before training*, so no published coefficient or distribution cell describes a group smaller than the floor. The floor value and the bucketing rule are stated in the model card (`data/model-card.md`).

This affects only the published artifacts. Your own implementation trains on your own unbucketed levels - though if you publish a replication, we ask you to apply the same discipline (see the replication template).
