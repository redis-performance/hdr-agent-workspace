# SEC-C-ALLOC-CEILING — C (HdrHistogram_c): C4

Status: **ISSUE FILED** — HdrHistogram/HdrHistogram_c issue #190 (created 2026-12-08 from the security breaker review).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — C4, severity INFO (bounded DoS).

## Finding

A ~30-byte compressed header with sig=5/highest=INT64_MAX drives hdr_init's counts alloc (~50-67 MB) plus counts_array (~9*counts_len ~ 75 MB) per decoded entry — ~10^6x amplification per entry, repeatable per log line. Bounded (payload cap exists) but worth an optional ceiling.

## Evidence

Static analysis of hdr_decode_compressed_v2 bounds at local 489c541; amplification arithmetic in SECURITY-BREAKER-REVIEW README.

## Affected versions

All C versions incl. 0.12.1.

## Planned fix

Optional: configurable max counts_len on decode (or lazy counts alloc). If taken, it is a behaviour/API addition — needs the parity map and maintainer sign-off; park unless a consumer reports it.

## Files

HdrHistogram_c/src/hdr_histogram_log.c (decode paths) + public header if a knob is added

## Tests

If implemented: tiny header with huge geometry rejected when over the cap; existing decode tests unchanged.

## Gates and rules

Park by default; only proceed if the user wants it. Same C gates.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
