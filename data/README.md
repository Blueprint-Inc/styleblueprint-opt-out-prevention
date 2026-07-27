# `data/` - the export quarantine

Every exported data artifact in this repository lives under `data/` - the
reference model fit, the feature mapping, and the banked aggregate
evaluation exports. Nothing under this path is hand-written; everything is
produced by the maintainers' export harness, which banks aggregates behind
a k-anonymity floor before anything is committed.

## Why a quarantine?

Concentrating every exported artifact under one path is a deliberate
containment decision. If a published artifact is ever found to expose a
value it should not (see [SECURITY.md](../SECURITY.md)), remediation
requires rewriting git history - and confining exports to `data/` means
`git filter-repo` can surgically rewrite this path's history without
touching the rest of the repository.

## Warning: history under this path may be rewritten

The git history of `data/` is **not stable**. Confirmed-exposure
remediation rewrites the affected history and force-pushes. If you fork or
clone this repository:

- do not build tooling that depends on stable commit hashes touching
  `data/`;
- after a remediation notice appears in `CHANGELOG.md`, re-clone or
  hard-reset rather than merging across the rewrite.

The initial exports land here in follow-up commits.
