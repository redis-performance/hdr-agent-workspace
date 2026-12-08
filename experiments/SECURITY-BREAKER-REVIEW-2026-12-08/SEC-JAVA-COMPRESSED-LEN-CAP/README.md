# SEC-JAVA-COMPRESSED-LEN-CAP — Java (HdrHistogram): J5

Status: **already in flight: HdrHistogram/HdrHistogram PR #227 (CVE-2026-14683: rejects negative / > remaining compressed length) — no new issue filed** (https://github.com/HdrHistogram/HdrHistogram/pull/227).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — J5, severity LOW.

## Finding

For non-array-backed ByteBuffers, `decodeFromCompressedByteBuffer` does `new byte[lengthOfCompressedContents]` with the attacker u32 (up to 2 GiB) before validation. Decompressed payload is bounded (~50 MB); the compressed copy is not.

## Evidence

Static: AbstractHistogram.java decodeFromCompressedByteBuffer else-branch.

## Affected versions

Java 2.2.2/2.2.3-SNAPSHOT (verified by inspection).

## Planned fix

Check `lengthOfCompressedContents <= buffer.remaining()` (and >= 0) before allocating/copying; throw IllegalArgumentException otherwise.

## Files

AbstractHistogram.java (decodeFromCompressedByteBuffer)

## Tests

Test: direct ByteBuffer with length field > remaining -> IllegalArgumentException, no big alloc; normal decode unchanged.

## Gates and rules

Same Java gates.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
