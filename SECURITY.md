# Security Policy

## Scope

The security concern specific to this repository is **data exposure in published artifacts**: any subscriber-level record, email address, per-contact score, or other value in the published files or git history that should have been aggregated away. If you believe you have found such a value anywhere in this repository - current files or history - please report it privately.

## How to report

Use GitHub's private vulnerability reporting on this repository:

1. Go to the repository's **Security** tab.
2. Click **Report a vulnerability** to open a private security advisory.

This routes the report privately to the repository maintainers. Please do **not** open a public issue, pull request, or discussion describing the exposed value or where it lives.

## Our commitment on confirmed reports

Confirmed data-exposure reports are remediated by removing and re-exporting the affected artifact **and rewriting the affected git history**, so the exposed value is gone from the repository, not merely from the tip. The remediation runbook:

1. **Remove and re-export.** The affected artifact under `data/` is regenerated through the export harness with the exposure corrected.
2. **Rewrite history.** `git filter-repo` is run against the `data/` path to strip the exposed value from all history. The `data/` quarantine exists exactly so this rewrite is surgical - see `data/README.md`.
3. **Trace propagation.** Using the traceability mapping, we enumerate the documentation that embeds values derived from the affected artifact - `docs/results.md` and the tier deltas in `docs/features.md` are the known embedding surfaces - and when the exposed value propagated into them, those paths are included in the **same** history rewrite.
4. **Force-push.** Branch protection on `main` is temporarily lifted for the force-push, then immediately re-enabled.
5. **Purge caches and forks.** We request that GitHub Support purge cached views and reachable dangling objects, and evaluate fork reachability of the rewritten history.
6. **Notice.** A remediation notice is added to `CHANGELOG.md` describing the affected artifact and the rewrite (never the exposed value itself).

## What this means for you

If you have cloned or forked this repository, a confirmed exposure remediation will rewrite history under `data/` (and any documentation paths the value propagated into) and force-push. Re-clone or hard-reset rather than merging across the rewrite.
