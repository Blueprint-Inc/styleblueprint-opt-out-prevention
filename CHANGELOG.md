# Changelog

All notable changes to the SOOP methodology and its published artifacts are
documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Routine production retrains are recorded as one-line entries with the model
version and evaluation metrics; feature-set or methodology changes bump the
spec version and regenerate the consistency set (see CONTRIBUTING.md).

## [Unreleased]

### Changed

- Production retrain 2026-12-30 (24-feature boosted-tree classifier with strict out-of-time evaluation split and 3 first-party newsletter exposure features; v2.0.0 public reference consistency set unchanged pending 30-day production validation): 11 iterations, strict out-of-time eval log loss 0.5243, ROC AUC 0.6891 (vs 0.6563 prior 21-feature logistic baseline), out-of-time 7-day holdout Spearman 0.9833.

## [2.0.0] - 2026-12-14

Leak-free 21-feature specification and full consistency-set regeneration.

### Changed

- **Feature set (23 -> 21 features across 2 tiers):** retired the 3 v1.0.0 site-behavior features (`site_visits_30d`, `site_visits_90d`, `days_since_last_visit`, which measured +0.00001 AUC noise in v1.0.0 ablation) and added `is_new_subscriber_30d` (binary indicator for `0 <= subscriber_tenure_days < 30`) to capture the early-tenure churn cliff that linear tenure under-weights.
- **Rate capping:** capped `click_rate_30d`, `click_rate_90d`, and `open_rate_30d` at `1.0`, and capped `click_rate_decay` at `5.0`, preventing multi-open/multi-click outlier distortion from privacy proxies and mail scanners.
- **Point-in-time `rfv_engagement_score` correction and disclosure:** fixed private-pipeline target leakage where historical training snapshots joined current-day `rfv_engagement_score` (which resets to 0 after unsubscribe). Documented the correction and its effect on eval metrics in `data/model-card.md`.
- **Recalibrated convergence and quality gates:** updated balanced class-weighted logistic regression gates in `sql/evaluate_gates.sql` and `docs/training-recipe.md` from v1.0.0 (`<= 0.25` log loss, `>= 0.85` AUC) to leak-free thresholds (`>= 2` iterations, `<= 0.62` balanced eval log loss, `>= 0.68` eval ROC AUC).
- **Consistency set regenerated (2026-12-14):** updated `data/feature-mapping.json`, `sql/feature_build.sql`, `sql/evaluate_gates.sql`, `docs/features.md`, `docs/training-recipe.md`, `docs/results.md`, `data/reference-fit.json`, `data/model-card.md`, and `data/datasheet.md`. Reference fit: 4 iterations, eval log loss 0.5843, eval ROC AUC 0.7366, 808,889 training rows / 162,476 eval rows (k-floor 1,000 distinct contacts with secondary suppression on residual `other` cells). Leak-free AudiencePoint ablation: -0.0094 AUC, +0.1036 log loss.
- **Production model:** 21-feature leak-free model promoted 2026-12-14 (4 iterations, eval log loss 0.5755, eval ROC AUC 0.7491, strictly monotonic out-of-time decile ordering with 36.5x D10-to-D1 unsubscribe lift).

## [1.0.1] - 2026-08-05

### Changed

- Consistency-set refresh (2026-08-05): re-exported reference fit + tier ablations with explicit `n_contacts`/`n_rows` datasheet cells (k-floor asserted on distinct contacts). Eval ROC AUC 0.9843, eval log loss 0.1022, 6 iterations. No methodology or feature-set change (no spec version bump).
## [1.0.0] - 2026-08-02

Public launch. Announced in StyleBlueprint's Field Notes #4.

- Full v1 methodology: auto-rest practice, suppress-decile-10 playbook, tiered 23-feature dictionary (RFV score credited to the Financial Times' model), ESP-neutral input contract with cold-start paths, runnable BigQuery ML recipe with gate calibration.
- Reference model card and datasheet: k-bucketed reference fit (6 iterations, eval log loss 0.112, ROC AUC 0.979 - see the model card for why this exceeds the production model's 0.940), coefficients under CC-BY-4.0.
- Production results: 33% campaign unsubscribe-rate reduction over matched 149-day windows with 38% send-volume growth; tier ablations published regardless of sign (AudiencePoint +0.0083 AUC; site-behavior tier no measurable lift).
- Model version at launch: 23-feature placement-inclusive production model (promoted 2026-07-19).

### Added

- Initial repository scaffold: governance documents (README, LICENSE, NOTICE,
  CONTRIBUTING, CODE_OF_CONDUCT, SECURITY), replication template and guide,
  the `data/` quarantine layout, issue and PR templates, and CI text guards.
