# Replications

This directory collects reports from teams that have replicated the SOOP
methodology on their own lists.

## What a replication is

A replication is a run of the published methodology - the feature set, the
training recipe, and ideally the auto-rest playbook - on a list other than
StyleBlueprint's, with the results reported in the standard template. A
replication does not have to be a success story: null results, negative
results, and "it worked but only after these changes" reports are all
valuable, and all merge under the same conditions.

Model-only replications (scoring without wiring the auto-rest playbook) are
welcome; say so in the template so readers know the unsub-rate impact
section is not applicable.

## How to submit

1. Copy [`TEMPLATE.md`](TEMPLATE.md) to a new file in this directory
   (suggested name: `YYYY-MM-your-org-or-handle.md`).
2. Fill in every section. The template's prohibitions are hard rules:
   no subscriber-level records, no email addresses, no per-contact scores.
3. Open a pull request. Sign off your commits (see CONTRIBUTING.md).

## Merge conditions

A replication report is merged when:

1. **It matches the template.** Every section of `TEMPLATE.md` is present
   and filled in (or explicitly marked not applicable, with a reason).
2. **It passes the maintainers' plausibility-and-privacy check.** The data
   is aggregate-only, and the reported metrics are internally consistent -
   for example, rates that imply counts should agree with the stated list
   scale, and evaluation metrics should be arithmetically possible for the
   stated window.

Merging is not an endorsement of the results. All entries here are
**self-reported and unverified** - the maintainers check plausibility and
privacy, not correctness, and each merged report is labeled accordingly.
