# Model Card: SOOP Opt-Out Propensity Reference Fit

This card follows the structure of Mitchell et al., ["Model Cards for Model Reporting"](https://arxiv.org/abs/1810.03993) (2019). It documents the **reference fit** published in [`reference-fit.json`](reference-fit.json) - a model the maintainers trained for publication, on the public feature set, via a scratch-model harness. It is **never the production model**, and it is not a drop-in model for your list: the methodology transfers, the coefficients do not. Retrain on your own data (see the [training recipe](../docs/training-recipe.md)).

## Model details

- **Developed by:** the StyleBlueprint SOOP maintainers.
- **Model type:** logistic regression, trained with BigQuery ML (`LOGISTIC_REG`), automatic class weighting, L2 regularization 0.1, custom deterministic evaluation split. The full options block, including the load-bearing `ls_init_learn_rate = 1.0`, is in [`reference-fit.json`](reference-fit.json) and explained in the [training recipe](../docs/training-recipe.md).
- **Features:** 23, in three tiers (core, optional site behavior, optional AudiencePoint) - defined one for one in the [feature dictionary](../docs/features.md).
- **Label:** `unsubscribed_in_30d` - did the subscriber unsubscribe within 30 days of the snapshot date?
- **Training data:** 4 monthly feature snapshots of the production list; each snapshot pairs a 90-day feature lookback with a 30-day label window. Full composition in the [datasheet](datasheet.md).
- **This reference fit:** trained 2026-08-05 on the k-bucketed public feature set via a scratch-model harness, and exported the same day. The production model is never retrained for publication and its artifacts are never exported directly.

## Intended use

- **Primary use:** rank-order subscribers by opt-out risk to drive the auto-rest playbook - `NTILE(10)` deciles over the eligible population, rest decile 10, release on score decay or cooldown. See the [methodology](../docs/methodology.md) and [playbook](../docs/playbook.md).
- **This model is a ranker, not a calibrated probability estimator.** Automatic class weighting inflates absolute predicted probabilities by roughly 20x relative to the true base rate. The ordering is what the playbook consumes; the raw probabilities are not meaningful risk estimates.
- **Out-of-scope uses:**
  - Reading the output as an absolute churn probability, or reporting "X% of the list is about to unsubscribe."
  - Individual-level determinations beyond send-frequency decisions - the model exists to decide *who gets rested from email sends*, nothing else.
  - Non-email channels (SMS, push, direct mail). The features are email-engagement features; nothing here is validated outside email.
  - Deploying the published coefficients on another list. The reference fit exists for verification of the method, not for transplant.

## Metrics: the reference fit

Evaluation is on a held-out split defined by a contact-level deterministic hash (`MOD(ABS(FARM_FINGERPRINT(email)), 5) = 0`, ~20% of contacts), so all of a subscriber's snapshots land on the same side of the split.

| Metric | Value | Gate threshold | Passed |
|--------|-------|----------------|--------|
| Training iterations | 6 | >= 2 | yes |
| Eval log loss | 0.1022 | <= 0.25 | yes |
| Eval ROC AUC | 0.9843 | >= 0.85 | yes |

All gates passed. Source: the maintainers' banked reference-fit export (`gates` block), reshaped into [`reference-fit.json`](reference-fit.json).

### Disclosure: the reference fit evaluates higher than production reports

The production model's own reported eval ROC AUC is **0.940** (after the placement-inclusive retrain promoted 2026-07-19; **0.896** before it). This reference fit evaluates at **0.9843** - noticeably higher than the production number - and you should know why before reading anything into it:

- **Different split.** The reference fit uses a contact-level deterministic split - every snapshot of a subscriber is on one side, so the model is never evaluated on a subscriber it partially trained on. Production uses BigQuery ML's row-level `AUTO_SPLIT`, which can place different snapshots of the same subscriber on both sides. The two AUC numbers are measured under different protocols and are not directly comparable.
- **Fresher training window.** The reference fit was trained on the 4 most recent monthly snapshots as of 2026-08-05; the production number reflects its own training window.
- **Bucketed categoricals.** The reference fit trains on the k-bucketed feature set (see "What is withheld" below), which alters the categorical encoding relative to production.

The reference fit exists so you can scrutinize the method and the coefficients. It is **not** a claim that adopters will see 0.98 - or any particular number - on their own list.

## Tier ablations

Both optional tiers were ablated under the same protocol: identical training data, the same contact-level evaluation split, the same gate protocol, results published whichever direction they point. Source: the maintainers' banked tier-ablations export, carried into `tier_ablations` in [`reference-fit.json`](reference-fit.json).

| Fit | Eval ROC AUC | Eval log loss | AUC delta vs full | Log loss delta vs full |
|-----|--------------|---------------|-------------------|------------------------|
| Full 23-feature fit | 0.9843 | 0.1023 | - | - |
| Without the AudiencePoint tier | 0.9827 | 0.1192 | -0.0016 | +0.0169 |
| Without the site-behavior tier | 0.9843 | 0.1024 | +0.00001 | +0.00008 |

Read honestly:

- **The AudiencePoint tier carries real signal.** Removing it costs 0.0016 AUC points (0.9843 to 0.9827) and worsens eval log loss by 0.0169. If you have the subscription, the tier earns its place.
- **On our stack, the site-behavior tier adds no measurable ranking lift.** The AUC delta is +0.00001 - noise. Adopters without site-identity data lose little on ranking quality. The tier's operational argument (site visits keep flowing for rested subscribers, keeping their score honest while fatigue decays - see the [feature dictionary](../docs/features.md)) stands separately from this measurement, but the measurement is what it is.

## Model-version provenance

| Date | Event |
|------|-------|
| 2026-02-28 | Production model deployed (21 features) |
| 2026-07-18 | Fast-track production retrain |
| 2026-07-19 | Placement-inclusive 23-feature model promoted (reported eval AUC 0.896 to 0.940) |
| 2026-07-27 | Launch reference fit trained and exported from the 23-feature methodology |
| 2026-08-05 | Consistency-set refresh: reference fit + tier ablations re-exported with explicit `n_contacts`/`n_rows` datasheet cells (k-floor on distinct contacts) |

## Training data

See the [datasheet](datasheet.md) for full composition, collection, and preprocessing. In brief: ~814,499 training rows built from 4 monthly snapshots of a ~200K-contact list; label is unsubscribed within 30 days of the snapshot date; positives are ~1.6% of rows.

## What is withheld, and why

- **No raw subscriber rows, no per-contact scores, no real email addresses.** Only aggregates - coefficients, evaluation metrics, and distribution counts - are published.
- **Categorical levels below the k-floor are bucketed.** Any level of a categorical feature covering fewer than 1,000 distinct contacts in the training window was bucketed to `other` *before training*, so no published coefficient or distribution cell describes a group smaller than 1,000 people - a published weight for a rare cell would otherwise let an observer reason about a small, identifiable subscriber group (the model-inversion concern).
- **"Reference fit" labeling is deliberate.** The artifact is published for verification and scrutiny; the intended adoption path is to retrain on your own data, not to load these weights.

## Caveats and recommendations

- **Deciles are relative.** `NTILE(10)` always yields a riskiest tenth; rest volume is a choice, not a measured risk threshold. Read the [playbook](../docs/playbook.md) section "Deciles are relative" twice, as instructed there.
- **Opens are inflated in the privacy-proxy era.** Apple Mail Privacy Protection auto-fires open pixels; open features are supporting signals only, and the RFV engagement score excludes opens entirely. See the [feature dictionary](../docs/features.md).
- **The one-iteration convergence failure is real.** This configuration can stall after one iteration, report success, and hand you a near-random model. `ls_init_learn_rate = 1.0` and the >= 2 iteration gate exist for that reason - see the troubleshooting section of the [training recipe](../docs/training-recipe.md), and re-verify convergence after any change to categorical bucketing.

## Update policy

Maintained under the maintenance loop in [CONTRIBUTING.md](../CONTRIBUTING.md): a routine production retrain is a one-line `CHANGELOG.md` entry; a feature-set or methodology change bumps the spec version and regenerates the full consistency set - feature dictionary, recipe SQL, this reference fit and card, the datasheet, and any affected aggregates.

## Provenance of every number

All figures in this card and in [`reference-fit.json`](reference-fit.json) derive from the maintainers' banked export-harness JSONs (the reference-fit export and the tier-ablations export, both generated 2026-08-05 behind the k-anonymity floor), plus the production model's own reported gate metrics for the provenance table above. Nothing here is hand-estimated.

## License

This model card and [`reference-fit.json`](reference-fit.json) are licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See [NOTICE](../NOTICE).
