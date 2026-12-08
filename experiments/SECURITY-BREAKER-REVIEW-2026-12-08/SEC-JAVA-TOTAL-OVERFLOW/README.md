# SEC-JAVA-TOTAL-OVERFLOW — Java (HdrHistogram): J3

Status: **HdrHistogram/HdrHistogram issue #233** (https://github.com/HdrHistogram/HdrHistogram/issues/233).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — J3, severity MEDIUM.

## Finding

`establishInternalTackingValues` sums counts into a long with no overflow check: two Long.MAX_VALUE counts decode to total=-2 (silent wrap). C rejects with EOVERFLOW (#159); Go also wraps.

## Evidence

poc/PocJava.java: `OK: total=-2 max=2` for count=Long.MAX_VALUE x2.

## Affected versions

Java 2.2.2/2.2.3-SNAPSHOT (verified); historical.

## Planned fix

Use Math.addExact and throw IllegalArgumentException (or saturate) on overflow during decode restat — decide saturate vs reject for parity with C (reject) vs Rust (checked).

## Files

AbstractHistogram.java (establishInternalTackingValues)

## Tests

Regression test: the x2 MAX_VALUE payload errors (or saturates, per decision); normal decodes unchanged.

## Gates and rules

Same Java gates; parity decision (saturate vs reject) belongs to the maintainer — see SEC-PARITY-DECISIONS.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
