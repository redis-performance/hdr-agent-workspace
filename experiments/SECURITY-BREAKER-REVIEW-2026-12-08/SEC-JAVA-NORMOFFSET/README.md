# SEC-JAVA-NORMOFFSET — Java (HdrHistogram): J4

Status: **HdrHistogram/HdrHistogram issue #234** (https://github.com/HdrHistogram/HdrHistogram/issues/234).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — J4, severity MEDIUM.

## Finding

Wire normalizingIndexOffset is stored unvalidated via setNormalizingIndexOffset during decode; offset 4096 with counts length 112 throws AIOOBE (Index -3984), and offsets in (0, countsLen] silently land counts at wrong indices. C reduces mod counts_len; Rust rejects non-zero; Go ignores.

## Evidence

poc/PocJava.java: J4 `THREW: ArrayIndexOutOfBoundsException: Index -3984 out of bounds for length 112`.

## Affected versions

Java 2.2.2/2.2.3-SNAPSHOT (verified).

## Planned fix

Reduce mod countsArrayLength on decode (mirror C) or reject non-zero (mirror Rust) — decision in SEC-PARITY-DECISIONS; either way never let it produce a negative normalized index.

## Files

AbstractHistogram.java (decodeFromByteBuffer)

## Tests

Regression: offset=4096 payload -> clean error or correct normalization, never AIOOBE; round-trip of rotated histograms unchanged.

## Gates and rules

Same Java gates + parity decision first.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
