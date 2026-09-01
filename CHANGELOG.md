# Changelog

All notable changes to the SOOP methodology and its published artifacts are
documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Routine production retrains are recorded as one-line entries with the model
version and evaluation metrics; feature-set or methodology changes bump the
spec version and regenerate the consistency set (see CONTRIBUTING.md).

## [Unreleased]

### Changed

- Production retrain 2026-09-01 (23-feature set unchanged): 6 iterations, eval log loss 0.0989, ROC AUC 0.9760.
- Production retrain 2026-08-15 (23-feature set unchanged): 6 iterations, eval log loss 0.1193, ROC AUC 0.9785.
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
