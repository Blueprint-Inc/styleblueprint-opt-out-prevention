# Replication report: [organization or handle]

> Status: self-reported / unverified
> Date: YYYY-MM-DD

<!--
HARD RULES - reports violating these will not be merged and the content
will be removed from the PR:

  * NO subscriber-level records of any kind.
  * NO email addresses (not even redacted or hashed ones).
  * NO per-contact scores, score lists, or row-level model output.

Everything in this report must be an aggregate. If a number describes
one person, it does not belong here.
-->

## List scale

<!-- Bucketed, not exact. Pick one: <10K / 10K-50K / 50K-200K /
     200K-1M / >1M active contacts. -->

## ESP and warehouse

<!-- Which email service provider and which data warehouse or database
     you ran the recipe against, e.g. "Klaviyo + BigQuery",
     "Mailchimp + Postgres". -->

## Evaluation window definition

<!-- The exact window(s) used for training and evaluation: snapshot dates,
     label horizon, and how the train/eval split was drawn. This is the
     section most needed to interpret your metrics - be precise. -->

## Exclusions

<!-- Which contacts or segments you excluded and why (e.g. brand-new
     subscribers below a tenure floor, transactional-only contacts,
     seed/internal addresses described in aggregate). -->

## Volume changes in window

<!-- Anything that changed send volume or cadence during the evaluation
     window (list growth spurts, re-engagement campaigns, seasonal sends,
     deliverability incidents). These confound before/after comparisons,
     so disclose them even if you think they were minor. -->

## Evaluation metrics

<!-- Model quality on your held-out data. At minimum: AUC and log loss.
     Include the baseline you compared against if you had one. -->

| Metric | Value |
|--------|-------|
| AUC | |
| Log loss | |

## Unsubscribe-rate impact

<!-- The playbook's effect, as a matched pre/post comparison: unsub rate
     over a comparable window before auto-rest vs after, with the windows
     and matching described. Mark "N/A - model-only replication" if you
     did not wire the playbook. -->

| Window | Unsub rate |
|--------|------------|
| Pre (dates) | |
| Post (dates) | |

## Methodology notes

<!-- Deviations from the published recipe: features you could not compute,
     substitutions you made, threshold or cooldown changes, and anything
     you learned that future replicators should know. -->
