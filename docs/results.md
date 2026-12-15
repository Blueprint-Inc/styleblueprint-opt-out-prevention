# Results: What Auto-Rest Did on Our Production List

This is what happened when we ran the [methodology](methodology.md) against our own six-figure active audience. Every number below comes from the maintainers' banked impact export (generated 2026-07-27) and the banked tier-ablations export - the same sources behind the [model card](../data/model-card.md). Nothing is hand-estimated, and the caveats travel with the numbers.

## Headline: a 33.3% lower unsubscribe rate on 38.2% more volume

We compared two matched 149-day windows around the model's production deployment on 2026-02-28:

| | Pre (2025-10-02 to 2026-02-27) | Post (2026-02-28 to 2026-07-26) |
|---|---|---|
| Days | 149 | 149 |
| Campaigns | 750 | 795 |
| Sends | 22,113,853 | 30,563,436 |
| Unsubscribes | 14,994 | 13,815 |
| Campaign unsub rate | 0.0678% | 0.0452% |

The campaign unsubscribe rate fell **33.3%** - from 0.0678% to 0.0452% - while send volume **grew 38.2%**. Volume-adjusted: at the pre-period rate, the post-period's 30.6M sends would have produced an expected 20,723 unsubscribes; the actual count was 13,815, or roughly **6,908 unsubscribes prevented**.

The measurement discipline, in one paragraph: both windows count **single-send campaigns only** (automations excluded), with campaigns named for welcome or retention flows excluded, over **matched window lengths**, and the expectation is **volume-adjusted** - the pre-period rate applied to the post-period's send count. We deliberately do **not** use cross-source status-history comparisons (counting unsubscribe events across all recording systems in each period): the set of systems recording those events changed between the two windows, so that comparison manufactures large, meaningless deltas. The campaign unsub rate is the one metric whose definition held constant across both periods.

## Which model generation earned this

A required disclosure: four model versions have been live at different points, and the measured 149-day window above belongs almost entirely to the first one.

- **2026-02-28 to 2026-07-18** - the original production model (21 features).
- **2026-07-18** - a fast-track retrain on the same feature set.
- **2026-07-19 to 2026-12-13** - the v1.0.0 placement-inclusive 23-feature model (reported eval AUC 0.896 to 0.940, later found to reflect private-pipeline point-in-time `rfv_engagement_score` leakage).
- **2026-12-14 onward** - the v2.0.0 leak-free 21-feature model (eval AUC 0.7491, eval log loss 0.5755, strictly monotonic out-of-time decile ordering with 36.5x D10-to-D1 unsubscribe lift).

The post window above therefore ran **~94% on the original 21-feature model**. The benefit measured above is attributable to that earlier model generation. The current v2.0.0 21-feature model's evaluation lives in the [model card](../data/model-card.md), not in this window - do not read the headline as a measurement of the current model.

## Weekly trend

The weekly campaign unsub rate, from the same export (calendar weeks; the deployment lands mid-week of 2026-02-23, and the week of 2025-09-29 is truncated by the window start):

| Week of | Rate | | Week of | Rate |
|---|---|---|---|---|
| 2025-10-06 | 0.0475% | | 2026-03-02 | 0.0412% |
| 2025-10-20 | 0.0748% | | 2026-03-16 | 0.0377% |
| 2025-10-27 | 0.0930% | | 2026-03-30 | 0.0344% |
| 2025-11-17 | 0.0531% | | 2026-04-13 | 0.0461% |
| 2025-12-01 | 0.0767% | | 2026-04-27 | 0.0414% |
| 2025-12-29 | 0.1086% | | 2026-05-25 | 0.0577% |
| 2026-01-19 | 0.0726% | | 2026-06-08 | 0.0441% |
| 2026-02-02 | 0.0620% | | 2026-06-22 | 0.0432% |
| 2026-02-16 | 0.0539% | | 2026-07-13 | 0.0426% |
| 2026-02-23 | 0.0758% | | 2026-07-20 | 0.0611% |

The shape is the honest story: pre-period weeks range widely and frequently sit at 0.06-0.09% (peaking at 0.1086% the week of 2025-12-29), while post-period weeks settle into 0.04-0.06%, with the best stretch (0.0344-0.0435%) in March and April 2026. The trend is not monotone - late-May and the final week of 2026-07-20 tick back up - but the post-period band sits visibly below the pre-period band.

One line on data quality: the weekly unsub-rate series itself intersects none of our known-bad measurement windows, because it is a raw campaign metric, not derived from model deciles. Any decile-correlated series would have to clip or annotate those windows - which matters in the next section.

## Suppression health

Lifetime flow through the rested tier (decile 10), over the full deployment:

- **Entries into decile 10:** 512,330
- **Exits from decile 10:** 494,385
- **Entry/exit ratio:** ~1.04 - inside the healthy 0.7-1.3 band described in the [playbook](playbook.md). Subscribers flow out of rest at nearly the rate they flow in; the tier is a revolving door, not a roach motel.

Two framing rules that must accompany these counts:

1. **The lifetime entry and exit counts include the July retrain reshuffles.** The model swaps of 2026-07-18 to 2026-07-22 re-ranked deciles broadly, and the churn recorded in that span is the model swap draining through the sync, not organic subscriber movement. The ratio is quoted with that churn included.
2. **"Unique ever suppressed" (105,595) is not "currently suppressed."** That figure counts every contact that ever entered decile 10 across the whole period, and it is inflated by the 30-day auto-release cycle - the same subscriber can be rested, released, and rested again. The number of contacts actually at decile 10 at export time was **19,464**. Never report the lifetime figure as a point-in-time suppression count.

## Tier ablations

Consistent with the [model card](../data/model-card.md), optional tiers are ablated under an identical protocol, and the results are published whichever direction they point:

- **The AudiencePoint tier carries clear signal (v2.0.0 leak-free ablation):** removing its 3 features costs **0.0094 AUC points** (0.7366 to 0.7272) and worsens balanced eval log loss by **+0.1036** (0.5843 to 0.6879, failing the `<= 0.62` balanced log-loss gate).
- **The v1.0.0 site-behavior tier was retired in v2.0.0:** in the v1.0.0 ablation, removing the 3 site-behavior features produced a +0.00001 AUC delta (noise). Version 2.0.0 retired those features and added `is_new_subscriber_30d` in the core tier.

Full ablation tables and the read-honestly notes are in the model card.

## What this measurement is not

- **It is not a randomized experiment.** Pre/post comparison on a live list means secular deliverability trends, content and cadence changes, and list-composition shifts all share credit with the model. We adjusted for volume; we could not adjust for the world.
- **The headline metric is not right-censored** - the campaign unsub rate is a same-send metric, fully observed for every send in both windows. But any 30-day-outcome statistic published elsewhere in this repo (for example, label-window statistics in the [datasheet](../data/datasheet.md)) understates the final month of its window, because the newest snapshots have not finished their label window. Carry that caveat wherever those figures appear.
- **These numbers regenerate.** Each maintenance-loop export re-runs the measurement against the then-current data; the [CHANGELOG](../CHANGELOG.md) notes which export version a given revision of this page reflects.

## Measuring it yourself

If you adopt the playbook, measure the same way we did: matched pre/post window lengths around your deployment date, single-send campaigns only, welcome and retention flows excluded, and a volume-adjusted expectation (your pre-period rate applied to your post-period send count) rather than raw unsubscribe counts. Above all, hold your metric's definition constant across both windows - if your event sources or send types changed between periods, the comparison is broken before you start. The full discipline, including the traps (never join current deciles to past sends, watch the entry/exit ratio), is in the [playbook's measurement-discipline section](playbook.md#6-measurement-discipline).
