# SOOP - StyleBlueprint Opt-Out Preventer

An open methodology for predicting email opt-out risk and auto-resting high-risk subscribers before they unsubscribe.

SOOP is published by StyleBlueprint, a small media company that runs a large regional email audience. We built this system for ourselves, run it in production, and are publishing the full methodology - the playbook, the feature set, the training recipe, and a reference model fit - so that other teams can replicate it on their own lists.

## What SOOP is

**Auto-rest comes first. The model is the engine.**

The core practice is *auto-rest*: predict which subscribers are about to opt out, rest them (pause sends) before they hit unsubscribe, and release them back into the sending population on a cooldown. An unsubscribe is permanent; a rest is not. Trading a few weeks of silence for a retained subscriber is almost always the right trade.

The model exists to power that playbook. It scores every active subscriber on opt-out risk from engagement history, tenure, and send-response patterns, and the playbook consumes those scores to decide who gets rested, when, and for how long. If you adopt only the scoring and skip the playbook, you have a dashboard; the retention effect comes from acting on the scores.

## Who this is for

Data-capable marketing and analytics teams: you write SQL, you have (or can get) your email engagement data in a queryable warehouse, and you have API access to your ESP so that resting and releasing subscribers can be automated. You do not need a data science team - the training recipe is designed to be runnable end to end by an analyst.

## What is in this repo

| Path | Contents |
|------|----------|
| `docs/` | The methodology: playbook, feature dictionary, input contract, training recipe, evaluation results, model card, and datasheet. *Coming in this repo* - these documents land in follow-up commits. |
| `sql/` | The feature-build and training-set SQL, written against the documented input contract. *Coming in this repo.* |
| `data/` | Exported reference artifacts: the reference model fit, feature mapping, and aggregate evaluation data. Every exported data artifact is quarantined under this path - see `data/README.md` for why, including the history-rewrite warning. |
| `replications/` | Community replication reports. Start with `replications/README.md` and `replications/TEMPLATE.md`. |

## Quickstart orientation

When the content documents land, the intended reading and working order is:

1. **Read the methodology** (`docs/`) - understand the auto-rest playbook and the modeling approach before touching any SQL.
2. **Map your inputs** - work through the input contract and map each required field to your own warehouse and ESP.
3. **Run the recipe** - build the feature set and train a model on your own data using the training recipe and the SQL in `sql/`.
4. **Wire the playbook** - connect scores to your ESP's automation so high-risk subscribers are rested and released on cooldown.

## A reference fit, not a drop-in model

The published model fit is a **reference fit**: it documents exactly what we trained, on what population, with what results, so you can verify your own implementation behaves comparably. It is trained on StyleBlueprint's audience and will not transfer directly to yours. **Retrain on your own data.** List composition, send cadence, and content mix all shift the feature distributions enough that a transplanted fit will mis-rank your subscribers.

## Licensing

This repository uses a split license:

- **Code and SQL** - [Apache License 2.0](LICENSE)
- **Documentation, model card, datasheet, and replication data** - [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

See [NOTICE](NOTICE) for the exact split.

## Contributing

Methodology proposals and replication reports are welcome - see [CONTRIBUTING.md](CONTRIBUTING.md) for how proposals are evaluated (including how we prove promising proposals out on production data) and [SECURITY.md](SECURITY.md) for reporting suspected data exposure in published artifacts.
