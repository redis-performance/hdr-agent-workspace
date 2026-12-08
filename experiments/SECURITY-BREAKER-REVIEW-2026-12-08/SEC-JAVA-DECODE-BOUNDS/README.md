# SEC-JAVA-DECODE-BOUNDS — Java (HdrHistogram): J1 + J2

Status: **HdrHistogram/HdrHistogram issue #232** (https://github.com/HdrHistogram/HdrHistogram/issues/232).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — J1 + J2, severity HIGH (AIOOBE DoS) / MEDIUM (silent negative count).

## Finding

`AbstractHistogram.fillCountsArrayFromSourceBuffer` has no dstIndex bounds check: a zero-run past countsArrayLength throws ArrayIndexOutOfBoundsException (dense and packed). And `count == Long.MIN_VALUE` (9xFF) makes `zc = -count` overflow, `zerosCount = (int) zc == 0`, so Long.MIN_VALUE is stored as a regular count and decode reports success.

## Evidence

poc/PocJava.java on OpenJDK 25, upstream de84b0a: J1 `Index 1000000 out of bounds for length 112` (dense+packed); J2 decode OK with negative count, re-encode throws.

## Affected versions

Java 2.2.2 / 2.2.3-SNAPSHOT (verified at de84b0a); likely older — check tags when filing.

## Planned fix

In fillCountsArrayFromSourceBuffer: throw IllegalArgumentException when `dstIndex + zerosCount > countsArrayLength` (and when dstIndex would overflow), and reject `count == Long.MIN_VALUE` before `-count`. Matches existing IllegalArgumentException error style.

## Files

HdrHistogram/src/main/java/org/HdrHistogram/AbstractHistogram.java

## Tests

Regression tests with the PocJava payloads (expect IllegalArgumentException, never AIOOBE, never a stored negative count); seed the existing fuzz targets with 9xFF; full mvn test.

## Gates and rules

Java repo PR to HdrHistogram/HdrHistogram; user opens/merges. Behaviour change => affected versions from tag source in the issue/PR.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
