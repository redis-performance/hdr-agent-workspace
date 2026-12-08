# SEC-PARITY-DECISIONS — All four ports: parity table in JAVA.md

Status: **NOT STARTED** (created 2026-12-08 from the security breaker review).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — parity table in JAVA.md, severity decisions.

## Finding

Cross-port divergences found by the review that need a maintainer decision before the fixes above can be parity-clean: NaN percentile (C=p100 vs Go/Rust/Java=first bucket); empty max (C/Java=0, Rust=u64::MAX, Go=positive); sig digits 0 (Java allows, C rejects, Go clamps); negative-count recording (C supports via *_values + *_capped #166, Go errors, Java silently accepts); wire normalizingIndexOffset (C mod / Go ignore / Rust reject / Java raw); decode error style in Java (unchecked exceptions vs errors elsewhere).

## Evidence

JAVA.md parity table + poc outputs; handoff-codex.md open decisions already list C NaN percentile.

## Affected versions

All current releases of all four ports.

## Planned fix

No code — a decision record. For each row: pick one behaviour, map affected versions from tag source (experiments/C-PORT-PARITY-2026-10-16 method), then schedule the alignment PRs. Each behaviour change is its own PR per AGENTS.md.

## Files

This README becomes the decision record; update as decisions land.

## Tests

n/a

## Gates and rules

Decisions are the maintainers'/user's. Nothing to merge here.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
