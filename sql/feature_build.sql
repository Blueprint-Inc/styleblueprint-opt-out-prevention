-- Copyright 2026 Blueprint Inc.
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--     http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

-- ===========================================================================
-- SOOP feature build
-- ===========================================================================
--
-- Builds the training table (soop_training_data) for the opt-out propensity
-- model from the input-contract tables (docs/input-contract.md):
--
--   required:  subscribers, sends, opens, clicks, unsubscribes
--   optional:  site_visits (site-behavior tier), placement_events
--              (AudiencePoint tier, plus the audiencepoint_engagement_score
--              column on subscribers)
--
-- What it produces: 4 monthly snapshots counting back from @scoring_date
-- (at -120, -90, -60, and -30 days). For each snapshot, every feature in the
-- feature dictionary (docs/features.md) is computed from a 90-day lookback
-- ending at the snapshot date, and the label unsubscribed_in_30d marks
-- whether the subscriber unsubscribed within the 30 days after it. Only
-- subscribers with 3 or more sends in the 90-day lookback are eligible
-- (everyone else is decile 0 / unscoreable - see docs/playbook.md).
--
-- Parameters: @scoring_date (DATE) - the training as-of date, usually today.
--   Run with e.g.:
--     bq query --use_legacy_sql=false \
--       --parameter=scoring_date:DATE:2026-07-01 < sql/feature_build.sql
--   If your client rejects query parameters in DDL statements, replace
--   @scoring_date with a scripting variable:
--     DECLARE scoring_date DATE DEFAULT CURRENT_DATE();
--
-- Table names are unqualified: run with a default dataset selected, or
-- prefix each table (and soop_training_data) with your project.dataset.
--
-- OMITTING AN OPTIONAL TIER
-- Blocks below are marked [OPTIONAL TIER: site behavior] and
-- [OPTIONAL TIER: AudiencePoint]. Two ways to run without a tier:
--   1. Quick path: create the optional table empty (same schema), and for
--      the AudiencePoint tier add audiencepoint_engagement_score as an
--      always-NULL column on subscribers. The SQL runs unchanged; the
--      tier's features collapse to their documented defaults (0 counts,
--      999 recency sentinels, 'no_event' placement, NULL score) and carry
--      no signal.
--   2. Clean path: delete the marked CTEs, JOINs, and output columns for
--      the tier, so the model never sees the columns at all. If you do,
--      also drop the matching entries from your local copy of
--      data/feature-mapping.json (this repo's CI checks the shipped files
--      against each other, not your fork).
-- Either way the model trains and operates; the measured deltas for each
-- tier are published in docs/results.md.
--
-- Every column name in the final SELECT matches the canonical public
-- feature names in docs/features.md and data/feature-mapping.json
-- one for one - CI enforces the correspondence.
-- ===========================================================================

CREATE OR REPLACE TABLE soop_training_data AS
WITH

-- 4 monthly snapshot dates: -120, -90, -60, -30 days from @scoring_date.
-- The most recent snapshot sits 30 days back so its forward label window
-- is fully observable as of @scoring_date.
snapshot_dates AS (
  SELECT snapshot_date
  FROM UNNEST(GENERATE_DATE_ARRAY(
    DATE_SUB(@scoring_date, INTERVAL 120 DAY),
    DATE_SUB(@scoring_date, INTERVAL 30 DAY),
    INTERVAL 30 DAY
  )) AS snapshot_date
),

-- Earliest unsubscribe per subscriber. Used to decide who was still an
-- active subscriber as of each snapshot date.
first_unsub AS (
  SELECT
    subscriber_id,
    MIN(unsubscribed_at) AS first_unsubscribed_at
  FROM unsubscribes
  GROUP BY subscriber_id
),

-- Subscribers active at each snapshot: subscribed on or before the
-- snapshot date and not yet unsubscribed as of it. Add your own exclusion
-- predicate here for internal, test, or seed addresses - anything your
-- team sends to that is not a real subscriber will distort both the
-- features and the labels.
active_at_snapshot AS (
  SELECT
    sd.snapshot_date,
    s.subscriber_id,
    s.subscribed_at,
    s.acquisition_source,
    s.email_domain_category,
    s.dma,
    -- [OPTIONAL TIER: AudiencePoint] provider-supplied column on subscribers
    s.audiencepoint_engagement_score
  FROM snapshot_dates sd
  CROSS JOIN subscribers s
  LEFT JOIN first_unsub fu
    ON s.subscriber_id = fu.subscriber_id
  WHERE DATE(s.subscribed_at) <= sd.snapshot_date
    AND (fu.first_unsubscribed_at IS NULL
         OR DATE(fu.first_unsubscribed_at) > sd.snapshot_date)
),

-- ---------------------------------------------------------------------------
-- Send fatigue (4 features)
-- ---------------------------------------------------------------------------
send_stats AS (
  SELECT
    sd.snapshot_date,
    se.subscriber_id,
    COUNTIF(se.sent_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 7 DAY)
            AND se.sent_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS sends_7d,
    COUNTIF(se.sent_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 30 DAY)
            AND se.sent_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS sends_30d,
    COUNTIF(se.sent_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
            AND se.sent_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS sends_90d,
    DATE_DIFF(sd.snapshot_date, DATE(MAX(se.sent_at)), DAY) AS days_since_last_send
  FROM snapshot_dates sd
  CROSS JOIN sends se
  WHERE se.sent_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND se.sent_at <= CAST(sd.snapshot_date AS TIMESTAMP)
  GROUP BY sd.snapshot_date, se.subscriber_id
),

-- ---------------------------------------------------------------------------
-- Click engagement (5 features)
--
-- Clicks are counted at the first-click-per-campaign grain: one qualifying
-- click per (subscriber, campaign), timestamped at the first click. This
-- mirrors the production implementation, where repeat clicks inside the
-- same campaign do not inflate the count. If your clicks table has no
-- campaign_id, substitute DATE(clicked_at) for campaign_id in the GROUP BY
-- below - per-day first clicks are a close stand-in for per-campaign ones.
-- ---------------------------------------------------------------------------
campaign_first_clicks AS (
  SELECT
    subscriber_id,
    campaign_id,
    MIN(clicked_at) AS first_clicked_at
  FROM clicks
  GROUP BY subscriber_id, campaign_id
),

click_stats AS (
  SELECT
    sd.snapshot_date,
    fc.subscriber_id,
    COUNTIF(fc.first_clicked_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 30 DAY)
            AND fc.first_clicked_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS clicks_30d,
    COUNTIF(fc.first_clicked_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
            AND fc.first_clicked_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS clicks_90d,
    DATE_DIFF(sd.snapshot_date, DATE(MAX(fc.first_clicked_at)), DAY) AS days_since_last_click
  FROM snapshot_dates sd
  CROSS JOIN campaign_first_clicks fc
  WHERE fc.first_clicked_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND fc.first_clicked_at <= CAST(sd.snapshot_date AS TIMESTAMP)
  GROUP BY sd.snapshot_date, fc.subscriber_id
),

-- ---------------------------------------------------------------------------
-- Open engagement (3 features) - same first-open-per-campaign grain.
-- Remember the feature dictionary's caveat: opens are inflated for
-- privacy-proxying mail clients. Capture them anyway; the model weights
-- them accordingly.
-- ---------------------------------------------------------------------------
campaign_first_opens AS (
  SELECT
    subscriber_id,
    campaign_id,
    MIN(opened_at) AS first_opened_at
  FROM opens
  GROUP BY subscriber_id, campaign_id
),

open_stats AS (
  SELECT
    sd.snapshot_date,
    fo.subscriber_id,
    COUNTIF(fo.first_opened_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 30 DAY)
            AND fo.first_opened_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS opens_30d,
    DATE_DIFF(sd.snapshot_date, DATE(MAX(fo.first_opened_at)), DAY) AS days_since_last_open
  FROM snapshot_dates sd
  CROSS JOIN campaign_first_opens fo
  WHERE fo.first_opened_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND fo.first_opened_at <= CAST(sd.snapshot_date AS TIMESTAMP)
  GROUP BY sd.snapshot_date, fo.subscriber_id
),

-- ---------------------------------------------------------------------------
-- [OPTIONAL TIER: site behavior] Site visits (3 features)
-- ---------------------------------------------------------------------------
visit_stats AS (
  SELECT
    sd.snapshot_date,
    sv.subscriber_id,
    COUNTIF(sv.visited_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 30 DAY)
            AND sv.visited_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS site_visits_30d,
    COUNTIF(sv.visited_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
            AND sv.visited_at <= CAST(sd.snapshot_date AS TIMESTAMP)) AS site_visits_90d,
    DATE_DIFF(sd.snapshot_date, DATE(MAX(sv.visited_at)), DAY) AS days_since_last_visit
  FROM snapshot_dates sd
  CROSS JOIN site_visits sv
  WHERE sv.visited_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND sv.visited_at <= CAST(sd.snapshot_date AS TIMESTAMP)
  GROUP BY sd.snapshot_date, sv.subscriber_id
),

-- ---------------------------------------------------------------------------
-- [OPTIONAL TIER: AudiencePoint] Inbox placement, point-in-time (2 features)
-- Latest placement event on or before each snapshot date. The event's own
-- timestamp drives the point-in-time predicate, never the time the row
-- arrived in your warehouse.
-- ---------------------------------------------------------------------------
placement_pit AS (
  SELECT
    sd.snapshot_date,
    pe.subscriber_id,
    ARRAY_AGG(pe.placement_state ORDER BY pe.event_at DESC LIMIT 1)[OFFSET(0)] AS placement_value,
    ARRAY_AGG(pe.event_at ORDER BY pe.event_at DESC LIMIT 1)[OFFSET(0)] AS placement_ts
  FROM snapshot_dates sd
  CROSS JOIN placement_events pe
  WHERE DATE(pe.event_at) <= sd.snapshot_date
  GROUP BY sd.snapshot_date, pe.subscriber_id
),

-- ---------------------------------------------------------------------------
-- Label: did the subscriber unsubscribe within the 30 days after the
-- snapshot date? This is why the unsubscribes table must carry timestamps -
-- a current-status flag cannot place the unsubscribe inside the window.
-- ---------------------------------------------------------------------------
unsub_labels AS (
  SELECT
    sd.snapshot_date,
    u.subscriber_id,
    1 AS unsubscribed_in_30d
  FROM snapshot_dates sd
  JOIN unsubscribes u
    ON DATE(u.unsubscribed_at) > sd.snapshot_date
   AND DATE(u.unsubscribed_at) <= DATE_ADD(sd.snapshot_date, INTERVAL 30 DAY)
  GROUP BY sd.snapshot_date, u.subscriber_id
),

-- ---------------------------------------------------------------------------
-- Assemble the 22 non-RFV features per (snapshot, subscriber), apply the
-- eligibility rule, and attach the label. Defaults mirror the reference
-- implementation: counts default to 0, recency sentinels to 999, and
-- rates stay NULL when the denominator is missing (missing data, not zero -
-- the training method handles NULLs natively).
-- ---------------------------------------------------------------------------
assembled AS (
  SELECT
    a.snapshot_date,
    a.subscriber_id,
    -- Send fatigue (4)
    COALESCE(s.sends_7d, 0) AS sends_7d,
    COALESCE(s.sends_30d, 0) AS sends_30d,
    COALESCE(s.sends_90d, 0) AS sends_90d,
    COALESCE(s.days_since_last_send, 999) AS days_since_last_send,
    -- Click engagement (5)
    COALESCE(ck.clicks_30d, 0) AS clicks_30d,
    SAFE_DIVIDE(ck.clicks_30d, s.sends_30d) AS click_rate_30d,
    COALESCE(ck.days_since_last_click, 999) AS days_since_last_click,
    SAFE_DIVIDE(ck.clicks_90d, s.sends_90d) AS click_rate_90d,
    SAFE_DIVIDE(
      SAFE_DIVIDE(ck.clicks_30d, s.sends_30d),
      SAFE_DIVIDE(ck.clicks_90d, s.sends_90d)
    ) AS click_rate_decay,
    -- Open engagement (3)
    COALESCE(op.opens_30d, 0) AS opens_30d,
    SAFE_DIVIDE(op.opens_30d, s.sends_30d) AS open_rate_30d,
    COALESCE(op.days_since_last_open, 999) AS days_since_last_open,
    -- [OPTIONAL TIER: site behavior] (3)
    COALESCE(v.site_visits_30d, 0) AS site_visits_30d,
    COALESCE(v.site_visits_90d, 0) AS site_visits_90d,
    COALESCE(v.days_since_last_visit, 999) AS days_since_last_visit,
    -- [OPTIONAL TIER: AudiencePoint] cross-platform score (1)
    a.audiencepoint_engagement_score,
    -- Subscriber profile (4)
    DATE_DIFF(a.snapshot_date, DATE(a.subscribed_at), DAY) AS subscriber_tenure_days,
    COALESCE(a.acquisition_source, 'unknown') AS acquisition_source,
    COALESCE(a.email_domain_category, 'other') AS email_domain_category,
    COALESCE(a.dma, 'unknown') AS dma,
    -- [OPTIONAL TIER: AudiencePoint] inbox placement (2)
    CASE
      WHEN pl.subscriber_id IS NULL THEN 'no_event'
      WHEN TRIM(COALESCE(pl.placement_value, '')) = '' THEN 'blank'
      ELSE pl.placement_value
    END AS inbox_placement_state,
    COALESCE(
      DATE_DIFF(a.snapshot_date, DATE(pl.placement_ts), DAY), 999
    ) AS days_since_placement_change,
    -- Label
    COALESCE(u.unsubscribed_in_30d, 0) AS unsubscribed_in_30d
  FROM active_at_snapshot a
  LEFT JOIN send_stats s
    ON a.snapshot_date = s.snapshot_date AND a.subscriber_id = s.subscriber_id
  LEFT JOIN click_stats ck
    ON a.snapshot_date = ck.snapshot_date AND a.subscriber_id = ck.subscriber_id
  LEFT JOIN open_stats op
    ON a.snapshot_date = op.snapshot_date AND a.subscriber_id = op.subscriber_id
  -- [OPTIONAL TIER: site behavior]
  LEFT JOIN visit_stats v
    ON a.snapshot_date = v.snapshot_date AND a.subscriber_id = v.subscriber_id
  -- [OPTIONAL TIER: AudiencePoint]
  LEFT JOIN placement_pit pl
    ON a.snapshot_date = pl.snapshot_date AND a.subscriber_id = pl.subscriber_id
  LEFT JOIN unsub_labels u
    ON a.snapshot_date = u.snapshot_date AND a.subscriber_id = u.subscriber_id
  -- Eligibility: 3+ sends in the 90-day lookback (docs/playbook.md, decile 0)
  WHERE COALESCE(s.sends_90d, 0) >= 3
),

-- ---------------------------------------------------------------------------
-- rfv_engagement_score (1 feature) - the 0-5 RFV composite from
-- docs/features.md, computed point-in-time per snapshot. Engagement events
-- are clicks and (where available) site visits; opens are deliberately
-- excluded. Because every step is rank-based, the score self-calibrates to
-- your list. Score 0 (ineligible / unknown) never appears here because the
-- eligibility filter above already removed unscoreable subscribers.
-- ---------------------------------------------------------------------------
rfv_events AS (
  SELECT
    sd.snapshot_date,
    c.subscriber_id,
    DATE(c.clicked_at) AS event_date
  FROM snapshot_dates sd
  CROSS JOIN clicks c
  WHERE c.clicked_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND c.clicked_at <= CAST(sd.snapshot_date AS TIMESTAMP)

  -- [OPTIONAL TIER: site behavior] site visits also count as engagement.
  -- With no site_visits table, delete this UNION ALL block; the score
  -- computes from clicks alone with the structure unchanged.
  UNION ALL
  SELECT
    sd.snapshot_date,
    sv.subscriber_id,
    DATE(sv.visited_at) AS event_date
  FROM snapshot_dates sd
  CROSS JOIN site_visits sv
  WHERE sv.visited_at >= TIMESTAMP_SUB(CAST(sd.snapshot_date AS TIMESTAMP), INTERVAL 90 DAY)
    AND sv.visited_at <= CAST(sd.snapshot_date AS TIMESTAMP)
),

-- Step 1: time-decay each event by age; Step 2: the three components.
-- Frequency counts distinct engagement days, not raw events, so one binge
-- session does not impersonate a habit.
rfv_components AS (
  SELECT
    snapshot_date,
    subscriber_id,
    DATE_DIFF(snapshot_date, MAX(event_date), DAY) AS recency_days,
    COUNT(DISTINCT event_date) AS frequency_days,
    SUM(CASE
      WHEN DATE_DIFF(snapshot_date, event_date, DAY) <= 7 THEN 1.0
      WHEN DATE_DIFF(snapshot_date, event_date, DAY) <= 30 THEN 0.8
      WHEN DATE_DIFF(snapshot_date, event_date, DAY) <= 60 THEN 0.5
      ELSE 0.25
    END) AS decayed_volume
  FROM rfv_events
  GROUP BY snapshot_date, subscriber_id
),

-- Step 3a: percentile-rank each component across the full eligible
-- population, per snapshot. More recent = higher recency rank; subscribers
-- with no engagement events rank at the bottom of every component.
rfv_ranked AS (
  SELECT
    a.snapshot_date,
    a.subscriber_id,
    PERCENT_RANK() OVER (
      PARTITION BY a.snapshot_date
      ORDER BY COALESCE(rc.recency_days, 9999) DESC
    ) AS recency_rank,
    PERCENT_RANK() OVER (
      PARTITION BY a.snapshot_date
      ORDER BY COALESCE(rc.frequency_days, 0) ASC
    ) AS frequency_rank,
    PERCENT_RANK() OVER (
      PARTITION BY a.snapshot_date
      ORDER BY COALESCE(rc.decayed_volume, 0) ASC
    ) AS volume_rank
  FROM assembled a
  LEFT JOIN rfv_components rc
    ON a.snapshot_date = rc.snapshot_date AND a.subscriber_id = rc.subscriber_id
),

-- Step 3b: weighted composite (40% recency, 30% frequency, 30% volume),
-- percentile-ranked again across the population.
rfv_composite AS (
  SELECT
    snapshot_date,
    subscriber_id,
    PERCENT_RANK() OVER (
      PARTITION BY snapshot_date
      ORDER BY 0.4 * recency_rank + 0.3 * frequency_rank + 0.3 * volume_rank ASC
    ) AS composite_pct
  FROM rfv_ranked
),

-- Step 3c: cut the composite into quintiles: 5 = top 20% (champion),
-- 1 = bottom 20% (inactive).
rfv_scores AS (
  SELECT
    snapshot_date,
    subscriber_id,
    CASE
      WHEN composite_pct >= 0.8 THEN 5
      WHEN composite_pct >= 0.6 THEN 4
      WHEN composite_pct >= 0.4 THEN 3
      WHEN composite_pct >= 0.2 THEN 2
      ELSE 1
    END AS rfv_engagement_score
  FROM rfv_composite
)

-- ---------------------------------------------------------------------------
-- Final projection: identifiers, the 23 features under their canonical
-- public names, the label, and the deterministic eval-split column.
-- The split is a stable hash of subscriber_id, so the same subscribers land
-- on the same side of the split on every run (~20% eval) and repeated
-- training runs are comparable without split noise. The training SQL
-- excludes subscriber_id and snapshot_date from the model inputs.
-- ---------------------------------------------------------------------------
SELECT
  a.subscriber_id,
  a.snapshot_date,
  -- Send fatigue (4)
  a.sends_7d,
  a.sends_30d,
  a.sends_90d,
  a.days_since_last_send,
  -- Click engagement (5)
  a.clicks_30d,
  a.click_rate_30d,
  a.days_since_last_click,
  a.click_rate_90d,
  a.click_rate_decay,
  -- Open engagement (3)
  a.opens_30d,
  a.open_rate_30d,
  a.days_since_last_open,
  -- RFV engagement score (1)
  r.rfv_engagement_score,
  -- [OPTIONAL TIER: site behavior] (3)
  a.site_visits_30d,
  a.site_visits_90d,
  a.days_since_last_visit,
  -- [OPTIONAL TIER: AudiencePoint] (3)
  a.audiencepoint_engagement_score,
  -- Subscriber profile (4)
  a.subscriber_tenure_days,
  a.acquisition_source,
  a.email_domain_category,
  a.dma,
  -- [OPTIONAL TIER: AudiencePoint] inbox placement (2 of the 3 above)
  a.inbox_placement_state,
  a.days_since_placement_change,
  -- Label
  a.unsubscribed_in_30d,
  -- Deterministic 20% eval split
  MOD(ABS(FARM_FINGERPRINT(a.subscriber_id)), 5) = 0 AS is_eval_split
FROM assembled a
JOIN rfv_scores r
  ON a.snapshot_date = r.snapshot_date AND a.subscriber_id = r.subscriber_id;
