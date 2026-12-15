# The Training Recipe: From Contract Tables to a Gated Model

This is the runbook for training your own opt-out propensity model. It assumes you have read the [methodology](methodology.md), filled the [input contract](input-contract.md), and skimmed the [feature dictionary](features.md) - by this point the work is running three SQL files in order and knowing how to judge what comes out.

The SQL is written for BigQuery and BigQuery ML, because that is what we run in production and BQML lets an analyst train a logistic regression without leaving SQL. The method itself - snapshot features, forward labels, logistic regression with class weighting, promotion gates - ports to any stack that can fit a logistic model; the gate calibration in step 3 applies unchanged.

## Prerequisites

Before running anything:

- **The input contract is filled.** The five required tables (`subscribers`, `sends`, `opens`, `clicks`, `unsubscribes`) exist in your warehouse with the columns defined in the [input contract](input-contract.md), plus `site_visits` and `placement_events` if you are using the optional tiers.
- **You meet the minimum data footprint** - roughly 7 months of event-level history, unsubscribe timestamps across that whole span, and on the order of 1,000 or more expected positive labels. The arithmetic and the cold-start paths for teams that fall short are in the input contract's [minimum data footprint](input-contract.md#minimum-data-footprint) section. Compute your expected positive count *before* you build anything.
- **A dataset you own** to hold the training table (`soop_training_data`) and the model (`soop_model`). The SQL files use unqualified names; run them with a default dataset selected or prefix the names with your project and dataset.

### A note on `email_domain_category`

The input contract asks the `subscribers` table to carry a mailbox-provider class, derived from the address domain. Any coarse, stable taxonomy works; here is the shape of a simple mapping to populate it with (adapt the provider lists to your audience):

```sql
CASE
  WHEN REGEXP_CONTAINS(LOWER(email), r'@gmail\.') THEN 'gmail'
  WHEN REGEXP_CONTAINS(LOWER(email), r'@(yahoo|ymail)\.') THEN 'yahoo'
  WHEN REGEXP_CONTAINS(LOWER(email), r'@(outlook|hotmail|live)\.') THEN 'outlook'
  WHEN REGEXP_CONTAINS(LOWER(email), r'@aol\.') THEN 'aol'
  WHEN REGEXP_CONTAINS(LOWER(email), r'@icloud\.') THEN 'apple'
  WHEN REGEXP_CONTAINS(LOWER(email), r'@(comcast|att|charter|spectrum|cox|verizon)\.') THEN 'isp'
  ELSE 'other'
END AS email_domain_category
```

Run it once when loading `subscribers`; the category is static per address. The training method encodes each level automatically, so the exact bucket names do not matter - consistency does.

## Step 1: build the training table - `sql/feature_build.sql`

```
bq query --use_legacy_sql=false \
  --parameter=scoring_date:DATE:2026-07-01 < sql/feature_build.sql
```

`@scoring_date` is the training as-of date, usually today. The build creates `soop_training_data`: 4 monthly snapshots at 120, 90, 60, and 30 days before `@scoring_date`, each pairing a 90-day feature lookback with a 30-day forward label window. Per snapshot it:

1. Selects subscribers who were active as of the snapshot date (subscribed on or before it, not yet unsubscribed).
2. Computes all 21 v2.0.0 features from the [feature dictionary](features.md), including the RFV engagement score inline, as of that date - no future data leaks backward.
3. Labels `unsubscribed_in_30d = 1` for subscribers whose unsubscribe timestamp falls inside the 30 days after the snapshot.
4. Applies the eligibility rule: 3 or more sends in the 90-day lookback. Subscribers below it are unscoreable (decile 0 in the [playbook](playbook.md)) and are excluded from training.
5. Adds `is_eval_split`, a deterministic 20% holdout: `MOD(ABS(FARM_FINGERPRINT(subscriber_id)), 5) = 0`. Because it hashes the subscriber id, the same subscribers land on the same side of the split on every run, so successive retrains are comparable without split noise.

**Optional tiers.** The site-behavior and AudiencePoint feature blocks are marked `[OPTIONAL TIER: ...]` in the SQL, and the file header documents two omission paths: stub the missing table empty (features collapse to inert defaults) or delete the marked blocks (the model never sees the columns). The model trains and operates either way; the measured deltas are published in the results section (`docs/results.md`).

**Sanity-check the output before training.** Row count should be roughly `eligible list size x 4`; check `COUNTIF(unsubscribed_in_30d = 1)` against your expected positive count, and confirm the eval split is near 20%.

## Step 2: train - `sql/train_model.sql`

```
bq query --use_legacy_sql=false < sql/train_model.sql
```

One statement: `CREATE OR REPLACE MODEL soop_model` over the training table, with the production OPTIONS block verbatim - logistic regression, `auto_class_weights = TRUE` (the positive label is rare; class weighting keeps the model from learning "predict nobody unsubscribes"), `l2_reg = 0.1`, `max_iterations = 20`, global explanations enabled, the custom split column, and `ls_init_learn_rate = 1.0`.

That last option is load-bearing and has its own warning block in the SQL file. Short version: with BigQuery's default line-search start, this configuration can stop after one iteration, *report success*, and hand you a near-random model. Do not remove the option, and do not skip step 3.

**Train on a candidate name, not over a model in production.** `CREATE OR REPLACE MODEL` is irreversible. Once you have a model your scoring pipeline depends on, train each retrain onto a versioned candidate name, run the gates against the candidate, and copy it over the production name only on a pass - that discipline is what makes a failed retrain a non-event.

## Step 3: gate the fit - `sql/evaluate_gates.sql`

```
bq query --use_legacy_sql=false < sql/evaluate_gates.sql
```

Never trust a fit that has not passed the gates. The file runs the iteration history, the held-out evaluation, your null-model log loss, and a combined verdict query whose `all_gates_passed` column is the promotion decision.

### The three gates, and how to calibrate them

| Gate | Threshold | Transfers to your list? |
|------|-----------|------------------------|
| Training iterations | `>= 2` | Yes, as-is. One iteration is the documented stall failure, always. |
| ROC AUC | `>= 0.68` | Yes, as-is (updated in v2.0.0 from 0.85 after removing point-in-time RFV engagement leakage from our private pipeline; honest leak-free opt-out propensity typically lands in the 0.70 to 0.78 range). |
| Log loss | `<= 0.62` | Under `auto_class_weights = TRUE`, BigQuery ML evaluates balanced log loss where a coin flip is `LN(2) ~= 0.693`. A ceiling of `0.62` catches the documented `0.691` line-search stall while admitting converged leak-free fits (~0.57 to 0.59). |

The log-loss ceiling must be computed, not copied, because log loss scales with your base unsubscribe rate. The calibration procedure:

1. **Compute your base rate** `p` - the positive fraction of `soop_training_data`. Query 3 in `sql/evaluate_gates.sql` does this.
2. **Compute your null-model log loss** - the log loss of the no-skill model that predicts `p` for everyone: `-(p * LN(p) + (1 - p) * LN(1 - p))`. Same query.
3. **Set your ceiling at roughly 2x that number.** A fit with real signal lands well below its null model; a fit near or above the null learned nothing. The 2x margin admits honest fits on noisier lists while still failing degenerate ones.
4. **Write your calibrated ceiling down** and reuse it for every retrain, recalibrating only if your base rate shifts materially.

**Worked instance (v2.0.0):** with `auto_class_weights = TRUE`, BigQuery ML reports *balanced* eval log loss, where a no-skill coin flip scores `LN(2) ~= 0.693` regardless of the underlying base rate. Our v2.0.0 production ceiling is `0.62`: converged leak-free models land around `0.57` to `0.59`, while a stalled line search lands around `0.691` and fails cleanly. If you evaluate unweighted log loss outside BigQuery ML, calibrate against your own unweighted null log loss (step 2 above) rather than copying `0.62`.

## Step 4: score and assign deciles

With a gated model, scoring is a prediction plus a rank. Build current features the same way the training build does - the feature CTEs in `sql/feature_build.sql` with a single snapshot at today's date, no label join and no split column - then:

```sql
WITH scored AS (
  SELECT
    subscriber_id,
    (SELECT prob FROM UNNEST(predicted_unsubscribed_in_30d_probs)
     WHERE label = 1) AS predicted_probability
  FROM ML.PREDICT(MODEL soop_model, (SELECT * FROM current_features))
)
SELECT
  subscriber_id,
  predicted_probability,
  NTILE(10) OVER (ORDER BY predicted_probability ASC) AS risk_decile
FROM scored;
```

`NTILE(10)` makes decile 10 the riskiest tenth of your eligible list *by construction* - a relative rank, not an absolute risk threshold, with real operating consequences. Everything from here forward - the scoring cadence, syncing deciles to your ESP, suppressing decile 10, decile 0 for the ineligible, release rules, and VIP handling - is the [playbook](playbook.md).

**Retrain monthly.** Feature distributions drift with season, content mix, and your own suppression feedback loop. Re-run steps 1 through 3 on a monthly cadence with a fresh `@scoring_date`; the gates decide whether each retrain is promoted.

## Troubleshooting

### The one-iteration, near-random fit

The most important failure class in this whole recipe, because it looks like success.

- **Symptoms:** training completes without error, but eval log loss sits around 0.69 (that is ln(2) - coin-flip loss), ROC AUC lands anywhere from ~0.5 to a deceptively respectable ~0.78, and `ML.TRAINING_INFO` shows exactly 1 iteration. The AUC is the trap: 0.78 can pass a glance while the model has learned almost nothing.
- **Cause:** BigQuery ML's line-search early stop. The first iteration makes under 1% loss progress at the default starting rate, the early-stop heuristic reads that as convergence, and training halts.
- **Fix:** confirm `ls_init_learn_rate = 1.0` is present in the OPTIONS block (it is in the shipped `sql/train_model.sql`) and re-run. If it is present and you still stall, your feature distributions may be the issue - in particular, heavy bucketing of categorical features (collapsing many levels into few) shifts the optimization surface enough that convergence needs re-verification. Check `ML.TRAINING_INFO` after any material change to how features are bucketed or encoded, not just the first time.
- **Backstop:** the iterations gate exists precisely so this class fails closed even if the option regresses. A one-iteration fit must never be promoted, whatever its AUC.

### Gate failure on a high-base-rate list

If your log loss fails the gate, check your null model *before* debugging features. On a high-churn list (say a 30-day base rate of 5 to 10%), the null-model log loss is already 0.20 to 0.33, and a ceiling copied from a lower-churn list is unattainable by any model, however good. Compute your null (query 3 in `sql/evaluate_gates.sql`), set the ceiling at roughly 2x it, and re-judge. If your log loss fails even your *own* calibrated ceiling while AUC passes, suspect a data problem in the label join - mislabeled or duplicated positives distort loss more than rank.

### Small lists and unstable fits

Below roughly 1,000 positive labels summed across all snapshots, expect unstable fits: coefficients that swing between retrains, AUC that moves several points on the same data, and gates that pass one month and fail the next. That is not a bug in the recipe - logistic regression needs positives to pin down 23 coefficients. Your options, in order of preference: add more snapshots (6 or 8 monthly snapshots instead of 4), wait for more history to accrue, or tighten to the core feature tier only (fewer coefficients to estimate). The degraded-mode guidance in the [input contract](input-contract.md#degraded-mode-fewer-or-closer-snapshots) covers the snapshot trade-offs. If you cannot reach a stable, gate-passing fit, do not suppress on a shaky one - a mis-ranked decile 10 rests the wrong tenth of your list.

---

For what the reference implementation achieved with this recipe - eval metrics, coefficients, and the measured deltas for each optional tier - see the results section (`docs/results.md`) and the model card (`data/model-card.md`). Those numbers are ours; the recipe above is how you get yours.
