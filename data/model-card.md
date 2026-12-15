# Model Card: SOOP Opt-Out Propensity Reference Fit

This card follows the structure of Mitchell et al., ["Model Cards for Model Reporting"](https://arxiv.org/abs/1810.03993) (2019). It documents the **reference fit** published in [`reference-fit.json`](reference-fit.json) - a model the maintainers trained for publication, on the public v2.0.0 feature set, via a scratch-model harness. It is **never the production model**, and it is not a drop-in model for your list: the methodology transfers, the coefficients do not. Retrain on your own data (see the [training recipe](../docs/training-recipe.md)).

## Model details

- **Spec version:** 2.0.0.
- **Developed by:** the StyleBlueprint SOOP maintainers.
- **Model type:** logistic regression, trained with BigQuery ML (`LOGISTIC_REG`), automatic class weighting, L2 regularization 0.1, custom deterministic evaluation split. The full options block, including the load-bearing `ls_init_learn_rate = 1.0`, is in [`reference-fit.json`](reference-fit.json) and explained in the [training recipe](../docs/training-recipe.md).
- **Features:** 21, in two tiers (18 core email/profile features, 3 optional AudiencePoint features) - defined one for one in the [feature dictionary](../docs/features.md). Version 2.0.0 retired the 3 v1.0.0 site-behavior features (which added +0.00001 AUC noise in v1.0.0 ablation), added the binary `is_new_subscriber_30d` early-tenure indicator, capped rate features at `1.0` (`click_rate_decay` at `5.0`), and enforced point-in-time `rfv_engagement_score` lookup.
- **Label:** `unsubscribed_in_30d` - did the subscriber unsubscribe within 30 days of the snapshot date?
- **Training data:** 4 monthly feature snapshots of the production list; each snapshot pairs a 90-day feature lookback with a 30-day label window. Full composition in the [datasheet](datasheet.md).
- **This reference fit:** trained 2026-12-14 on the k-bucketed public v2.0.0 feature set via a scratch-model harness, and exported the same day. The production model is never retrained for publication and its artifacts are never exported directly.

## Intended use

- **Primary use:** rank-order subscribers by opt-out risk to drive the auto-rest playbook - `NTILE(10)` deciles over the eligible population, rest decile 10, release on score decay or cooldown. See the [methodology](../docs/methodology.md) and [playbook](../docs/playbook.md).
- **This model is a ranker, not a calibrated probability estimator.** Automatic class weighting inflates absolute predicted probabilities relative to the true base rate. The ordering is what the playbook consumes; the raw probabilities are not meaningful risk estimates.
- **Out-of-scope uses:**
  - Reading the output as an absolute churn probability, or reporting "X% of the list is about to unsubscribe."
  - Individual-level determinations beyond send-frequency decisions - the model exists to decide *who gets rested from email sends*, nothing else.
  - Non-email channels (SMS, push, direct mail). The features are email-engagement features; nothing here is validated outside email.
  - Deploying the published coefficients on another list. The reference fit exists for verification of the method, not for transplant.

## Metrics: the reference fit

Evaluation is on a held-out split defined by a contact-level deterministic hash (`MOD(ABS(FARM_FINGERPRINT(email)), 5) = 0`, ~20% of contacts), so all of a subscriber's snapshots land on the same side of the split.

| Metric | Value | Gate threshold | Passed |
|--------|-------|----------------|--------|
| Training iterations | 4 | >= 2 | yes |
| Eval log loss | 0.5843 | <= 0.62 | yes |
| Eval ROC AUC | 0.7366 | >= 0.68 | yes |

All gates passed. Source: the maintainers' banked v2.0.0 reference-fit export (`gates` block), reshaped into [`reference-fit.json`](reference-fit.json).

### Disclosure: why v2.0.0 eval AUC (0.7366) is lower than v1.0.0 (0.9843)

In December 2026, while investigating a production decile-calibration anomaly, we discovered point-in-time target leakage in our private training pipeline's `rfv_engagement_score` join:

- **What leaked in v1.0.0:** our private training query joined each historical snapshot row to the subscriber's *current* `rfv_engagement_score` table rather than the score as of the snapshot date. Because unsubscribed contacts are reset to `rfv_engagement_score = 0` after they unsubscribe, 100% of historical positive rows carried `rfv_engagement_score = 0` at training time. That post-outcome zero inflated v1.0.0 eval ROC AUC to 0.9843 (reference fit) and 0.940 (production) and compressed eval log loss to ~0.10.
- **What v2.0.0 fixes:** `rfv_engagement_score` is now joined strictly point-in-time as of each snapshot date from historical score-change records. With the leak removed, the true leak-free eval ROC AUC is **0.7366** on the k-bucketed reference fit (and **0.7491** on the unbucketed production model promoted 2026-12-14, with strictly monotonic out-of-time decile ordering: Spearman rank correlation 1.0000 and 36.5x D10-to-D1 unsubscribe lift).
- **Updated gate thresholds:** balanced class-weighted logistic regression on a clean ~1.8% base-rate churn task has a null log-loss bound of `ln(2) = 0.693`. The v1.0.0 gates (`<= 0.25` log loss, `>= 0.85` AUC) were calibrated to the leaked regime and are impossible for a clean model to meet. Version 2.0.0 recalibrates the gates to `>= 2` iterations, `<= 0.62` balanced eval log loss, and `>= 0.68` eval ROC AUC.
- **Note for adopters:** the public SQL in `sql/feature_build.sql` always instructed adopters to compute `rfv_engagement_score` as of `snapshot_date`. If you followed the public SQL cleanly, your own AUC was always in the realistic 0.70-0.80 band - not 0.98. This disclosure corrects our published reference metrics to match that reality.

## Tier ablations

The remaining optional tier (AudiencePoint) was ablated under the same v2.0.0 leak-free protocol: identical training data, the same contact-level evaluation split, the same gate protocol, results published whichever direction they point. The v1.0.0 site-behavior tier was retired in v2.0.0 after v1.0.0 ablation measured +0.00001 AUC noise. Source: the maintainers' v2.0.0 ablation check, carried into `tier_ablations` in [`reference-fit.json`](reference-fit.json).

| Fit | Iterations | Eval ROC AUC | Eval log loss | AUC delta vs full | Log loss delta vs full |
|-----|------------|--------------|---------------|-------------------|------------------------|
| Full 21-feature v2.0.0 fit | 4 | 0.7366 | 0.5843 | - | - |
| Without the AudiencePoint tier | 2 | 0.7272 | 0.6879 | -0.0094 | +0.1036 |

Read honestly:

- **Under leak-free evaluation, the AudiencePoint tier carries even clearer signal than v1.0.0 showed.** Removing its 3 features costs **0.0094 AUC points** (0.7366 to 0.7272) and worsens balanced eval log loss by **+0.1036** (0.5843 to 0.6879, causing the ablated model to stop at 2 iterations near the 0.693 null bound and fail the `<= 0.62` log-loss gate). If you have the subscription, the tier earns its place.
- **If you do not have AudiencePoint:** the core 18-feature model still ranks subscribers meaningfully (`0.7272` ROC AUC), though you may need to tune `l2_reg` or `ls_init_learn_rate` to achieve tighter log-loss convergence on your own list.

## Model-version provenance

| Date | Event |
|------|-------|
| 2026-02-28 | Production model deployed (21 features) |
| 2026-07-18 | Fast-track production retrain |
| 2026-07-19 | Placement-inclusive 23-feature model promoted (reported eval AUC 0.896 to 0.940; later found to reflect private-pipeline PIT `rfv_engagement_score` leakage) |
| 2026-07-27 | Launch reference fit trained and exported from the v1.0.0 23-feature methodology |
| 2026-08-05 | v1.0.0 consistency-set refresh: reference fit + tier ablations re-exported with explicit `n_contacts`/`n_rows` datasheet cells (k-floor on distinct contacts) |
| 2026-12-14 | **v2.0.0 leak-free 21-feature spec:** fixed private-pipeline PIT `rfv_engagement_score` join, retired 3 site-behavior features, added `is_new_subscriber_30d`, capped rate features, recalibrated gates (`>= 0.68` AUC, `<= 0.62` balanced log loss). Production model promoted (eval AUC 0.7491, eval log loss 0.5755, 4 iterations); v2.0.0 reference fit exported (eval AUC 0.7366, eval log loss 0.5843, 4 iterations) |

## Training data

See the [datasheet](datasheet.md) for full composition, collection, and preprocessing. In brief: 808,889 training rows built from 4 monthly snapshots of a ~200K-contact list; label is unsubscribed within 30 days of the snapshot date; positives are 1.76% of rows.

## What is withheld, and why

- **No raw subscriber rows, no per-contact scores, no real email addresses.** Only aggregates - coefficients, evaluation metrics, and distribution counts - are published.
- **Categorical levels below the k-floor are bucketed.** Any level of a categorical feature covering fewer than 1,000 distinct contacts in the training window was bucketed to `other` *before training*, with secondary suppression applied whenever the residual `other` bucket would itself contain fewer than 1,000 distinct contacts. No published coefficient or distribution cell describes a group smaller than 1,000 people.
- **"Reference fit" labeling is deliberate.** The artifact is published for verification and scrutiny; the intended adoption path is to retrain on your own data, not to load these weights.

## Caveats and recommendations

- **Deciles are relative.** `NTILE(10)` always yields a riskiest tenth; rest volume is a choice, not a measured risk threshold. Read the [playbook](../docs/playbook.md) section "Deciles are relative" twice, as instructed there.
- **Opens are inflated in the privacy-proxy era.** Apple Mail Privacy Protection auto-fires open pixels; open features are supporting signals only, capped at `1.0`, and the RFV engagement score excludes opens entirely. See the [feature dictionary](../docs/features.md).
- **Point-in-time joins are mandatory for derived scores.** Any subscriber-level score table that resets on unsubscribe (such as `rfv_engagement_score`) must be joined as of each historical `snapshot_date`, never as of today. Always verify out-of-time decile monotonicity on sends that occurred *after* the latest training label window.
- **The one-iteration convergence failure is real.** This configuration can stall after one iteration, report success, and hand you a near-random model. `ls_init_learn_rate = 1.0` and the `>= 2` iteration gate exist for that reason - see the troubleshooting section of the [training recipe](../docs/training-recipe.md), and re-verify convergence after any change to categorical bucketing.

## Update policy

Maintained under the maintenance loop in [CONTRIBUTING.md](../CONTRIBUTING.md): a routine production retrain is a one-line `CHANGELOG.md` entry; a feature-set or methodology change bumps the spec version and regenerates the full consistency set - feature dictionary, recipe SQL, this reference fit and card, the datasheet, and any affected aggregates.

## Provenance of every number

All figures in this card and in [`reference-fit.json`](reference-fit.json) derive from the maintainers' banked v2.0.0 export-harness JSON (generated 2026-12-14 behind the k-anonymity floor) and the matched v2.0.0 AudiencePoint ablation run, plus the production model's own reported gate metrics for the provenance table above. Nothing here is hand-estimated.

## License

This model card and [`reference-fit.json`](reference-fit.json) are licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See [NOTICE](../NOTICE).
