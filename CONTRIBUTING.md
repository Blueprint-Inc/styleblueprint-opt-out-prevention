# Contributing to SOOP

Thank you for your interest in improving the StyleBlueprint Opt-Out Preventer. This document explains how contributions are licensed, how methodology proposals are evaluated, and how the published artifacts are maintained.

## Developer Certificate of Origin (DCO)

We use the [Developer Certificate of Origin](https://developercertificate.org/) rather than a CLA. There is no contributor license agreement to sign. By signing off on a commit you certify that you have the right to submit the work under this repository's licenses.

Every commit must carry a sign-off line in exactly this form:

```
Signed-off-by: Your Name <you@example.com>
```

Use your real name and a reachable email address. Git adds the line for you with:

```
git commit -s
```

Pull requests with unsigned commits will be asked to amend before review.

## Contribution posture

This is a working methodology maintained by a small team, not a support product. Expect the following:

- **No response SLA.** We read everything, but we do not commit to a response timeline.
- **Promising proposals get proven out on production data.** When the maintainers judge a proposal promising, we implement it, test it, and prove it out on StyleBlueprint production data - approximately 800K training rows built from 4 monthly snapshots of a roughly 200K-contact list - typically within 30 to 60 days. **Results are published either way**, whether the proposal wins, loses, or comes out mixed.

### What makes a proposal evaluable

Before proposing, check your idea against the three adjudication inputs the maintainers use:

1. **Computable from the input contract.** The proposal must be derivable from the data defined in the input contract (docs land in this repo alongside the methodology). If it requires data most teams do not have, it cannot become part of the shared methodology.
2. **Plausible mechanism.** There must be a credible story for *why* the change should predict opt-out, not just a pattern noticed in one dataset.
3. **Testable on the production population.** We must be able to evaluate it on the StyleBlueprint production population described above, using the published evaluation methodology.

### How results are judged

- **Decision rule for mixed results:** proposals are held to the same gate-plus-lift standard as the published evaluation methodology - a change must pass the quality gates *and* show lift over the current model to be adopted. A change that helps one metric while failing a gate is declined.
- **Finality:** the maintainers' decision on a proposal is final. Declined proposals may be reopened if new evidence is presented - "new evidence" means new data or a new mechanism argument, not a restatement.

### The proving-out workflow

- Proposal pull requests remain **open** while under evaluation, labeled `proving-out`.
- Prove-out results are published **only via the maintainers' export harness** - banked, k-anonymity-floored JSON aggregates. Contributors cannot publish raw evaluation output from our production data, and we will not merge PRs that embed it.

## The maintenance loop

The published artifacts are kept consistent with the production system as follows:

- **Routine production retrain:** a one-line entry in `CHANGELOG.md` recording the model version and its evaluation metrics. No other artifacts change.
- **Feature-set or methodology change:** a spec version bump plus regeneration of the full consistency set - the feature dictionary, the recipe SQL, the reference fit and model card, the datasheet, and any affected published aggregates. A methodology change is not done until every member of that set agrees with it.

## Warning: `data/` history may be rewritten

All exported data artifacts are quarantined under `data/` precisely so that confirmed-exposure remediation (see [SECURITY.md](SECURITY.md)) can surgically rewrite that path's git history. If you have forks or clones, be aware that the history of `data/` is **not stable** - a confirmed data-exposure report will result in history rewriting and a force-push. Do not build tooling that depends on stable commit hashes touching `data/`.
