# The SOOP Methodology: Auto-Rest

This document is the headline of the SOOP release. It explains the practice we run in production - auto-rest - and the propensity model that powers it. Read this before the playbook, the feature dictionary, or any SQL: everything else in this repo exists to implement what is described here.

## The practice: predict, rest, release

Most senders mail their list until people unsubscribe, and then lose them forever. The most commonly cited reason for unsubscribing is the simplest one: too many emails. Which means most unsubscribes are not a rejection of your content - they are a rejection of your cadence, delivered through the only control the subscriber has. An unsubscribe is a permanent answer to a temporary problem.

Auto-rest inverts the default. Instead of waiting for the unsubscribe:

1. **Predict** - score every eligible subscriber on their likelihood of opting out in the near future, using their engagement history, send exposure, and tenure.
2. **Rest** - pause sends to the highest-risk slice of the list *before* they hit unsubscribe. A rested subscriber gets silence, not another reason to leave.
3. **Release** - return rested subscribers to normal sending when their risk recedes or a cooldown expires. A rest is temporary by construction; nobody is parked forever.

The trade is a few weeks of not mailing someone versus losing them permanently. That trade is almost always worth taking.

### Why resting works: the loop is self-correcting

Send fatigue is the strongest opt-out predictor in our model - recent send counts and days-since-last-send carry more signal than any engagement feature. That fact is what makes auto-rest more than a suppression list: when you rest a high-risk subscriber, their fatigue features (sends in the last 7 and 30 days, recency of last send) decay on their own. At the next scoring pass, the same model that flagged them scores them lower. Risk recedes *because* you rested them, and the release happens naturally.

The system is a feedback loop, not a filter. Suppression reduces the very inputs that caused the suppression, so scores improve within one or two scoring cycles for most rested subscribers. A cooldown-based auto-release (ours is 30 days - see the [playbook](playbook.md)) backstops the rare subscriber whose engagement decay outpaces their fatigue relief.

### Why this is worth publishing

Most ESPs ship one of the two halves natively: a churn or opt-out risk score the marketer must wire into their own segments and flows, or automated volume throttling that is not keyed to an explicit risk ranking - static frequency caps, and more recently AI-assigned per-user send caps. The full closed loop as a first-class primitive - rank every subscriber by opt-out risk, automatically rest the riskiest slice to zero sends before they unsubscribe, and automatically release them back under explicit rules - is still almost never shipped as a native, zero-config feature. The closest any ESP came was Sailthru, whose nightly opt-out-likelihood predictions could trigger a cool-down flow that suppressed sends until predicted risk fell (Sailthru is now part of Zeta); even there, the rest and release mechanics were recipes the marketer instantiated, not a built-in state machine. You can assemble the loop yourself on several platforms - a flow keyed on a churn-risk score is the common pattern - and many teams do. The gap this repo fills is the loop as a shipped, opinionated practice with explicit rest and release states, plus the model design, reference coefficients, and production results to scrutinize. We built it for our own list, ran it in production against a six-figure active audience, and measured the effect. The results are published in this repo's results section (`docs/results.md`), and the practice is reproducible by any team that can run SQL against its own email data. That is what this repo is for.

## The engine: an opt-out propensity model

The model exists to power the playbook. It answers one question: *of everyone eligible to receive mail, who is most likely to unsubscribe soon?* Everything about its design follows from that question being a ranking problem, not a prediction problem - the playbook acts on the riskiest slice of the list, so what matters is ordering subscribers correctly, not estimating any individual's probability precisely.

### Model form

- **Type:** logistic regression, trained with BigQuery ML (`LOGISTIC_REG`) with automatic class weighting. Unsubscribes are rare (a low single-digit percentage of the list in any 30-day window), and class weighting keeps the fit honest against that imbalance. The recipe is plain SQL; the training run is documented end to end in the training recipe so an analyst can execute it without a data science team.
- **Label:** `unsubscribed_in_30d` - did this subscriber unsubscribe within 30 days of the snapshot date?
- **Training population:** monthly feature snapshots (we use 4, spanning roughly the last 120 days), each pairing a 90-day feature lookback with a 30-day label window. Multiple snapshots per subscriber give the model examples of the same person at different fatigue and engagement states.

Logistic regression is a deliberate choice, not a limitation. It trains in minutes on warehouse SQL, its coefficients are inspectable (you can see *why* a subscriber ranks high), and for a ranking task on tabular engagement features it gives up little to heavier model classes while being dramatically easier to audit, retrain, and reason about.

### Features: 23, in three tiers

The model uses 23 features, defined precisely in the feature dictionary (`docs/features.md`). They come in three tiers, and the tiering matters for adoption: **the model trains and operates on the core tier alone.** The optional tiers add measured lift; they are not prerequisites.

**Core tier** - computable from any ESP's event data plus basic profile fields:

- *Send fatigue* - sends in the last 7, 30, and 90 days; days since last send. The workhorse tier-within-the-tier: these features drive both the prediction and the self-correcting release loop.
- *Click engagement* - clicks and click rate over 30 days, days since last click, 90-day click rate, and click-rate decay (the 30-day rate over the 90-day rate - a falling ratio is a subscriber going quiet).
- *Open engagement* - opens, open rate, and open recency. Open data is inflated for subscribers on privacy-proxying mail clients, so treat opens as a supporting signal, not a primary one; the model still extracts value from them for the rest of the list.
- *Engagement score* - a 0-5 recency/frequency/volume score, published in full in the feature dictionary and credited to the Financial Times' RFV model for publishers.
- *Subscriber profile* - tenure in days, acquisition source, email-domain category, and market/region. Categorical features the model encodes automatically.

**Optional site-behavior tier** - site visits over 30 and 90 days and days since last visit. These are valuable precisely because they are independent of sending: a subscriber you have rested generates no email events, but if they are still reading your site, that signal keeps their score honest while their fatigue features decay.

**Optional AudiencePoint tier** - AudiencePoint is a data partner whose cross-platform engagement and inbox-placement signals feed three features: a cross-platform engagement score, the subscriber's current inbox-placement state, and days since that placement last changed. The cross-platform score is measured independently of your own sends and is unaffected by open-inflating mail clients, and the placement features tell the model something nothing in your own event stream can: whether your mail is landing in the inbox at all. This tier's contribution is measured - the published ablation (core versus core-plus-AP) quantifies the lift, and the numbers live in this repo's results section and the model card (`data/model-card.md`).

Each optional tier's performance delta versus the core set is published from the same ablation protocol, whichever direction the numbers point.

### Ranking: deciles via NTILE(10)

The model's probability outputs are converted to a 1-10 decile with `NTILE(10)` over all *eligible* subscribers, ordered by predicted probability. Decile 10 is the riskiest tenth of the eligible list; decile 1 is the safest. Subscribers with too little send history to score (fewer than 3 sends in the last 90 days) are held out as decile 0 - ineligible, not low-risk.

Deciles, not raw probabilities, are the operating unit on purpose. The playbook's core action - rest decile 10 - is a *volume* decision: you are always resting the riskiest 10% of your eligible list, whatever the absolute risk level of that slice happens to be. The playbook covers the implications of that framing in detail; do not skip that section.

### Retraining: monthly, behind quality gates

The model is retrained on a monthly cadence, and no retrain ever lands blind. Each training run produces a *candidate* model - never trained onto the production model's name - which must pass all of the following before promotion:

- **Convergence:** at least 2 training iterations. A model that stops after one iteration has not learned; it has initialized.
- **Fit quality:** evaluation log loss at or below a ceiling calibrated to the list's base rate (the training recipe shows how to derive your ceiling from your null-model log loss).
- **Ranking quality:** ROC AUC of at least 0.85 on held-out evaluation data.

Only a candidate that clears every gate replaces the production model, and the previous production model is backed up first so a bad promotion can be rolled back. A candidate that fails leaves production untouched. The gates exist because silent training failures are real: the training recipe documents a failure mode where a bad learn-rate initialization produced a near-random model that would have shipped without the gates. Gate calibration and troubleshooting are covered in the training recipe.

## The reference fit: retrain on your own list

This repo publishes a reference fit - the coefficients and evaluation metrics of a model trained on our production audience - in the model card (`data/model-card.md`). It exists so you can verify your own implementation: build the features, train on your data, and check that your model's shape and quality look comparable.

It is **not** a drop-in model. List composition, send cadence, content mix, and acquisition sources all shift feature distributions enough that a transplanted fit will mis-rank your subscribers. The methodology transfers; the coefficients do not. Retrain on your own list, gate the result, and let your own model do the ranking.

## Where to go next

1. **[The playbook](playbook.md)** - the suppress-decile-10 operating procedure: eligibility, ESP enforcement, release rules, VIP protection, and how to measure the system without fooling yourself.
2. **The feature dictionary and input contract** - every feature's definition and the source data it needs.
3. **The training recipe** - the feature-build and training SQL, gate calibration, and troubleshooting.
4. **The results section and model card** - what this produced on our production list.
