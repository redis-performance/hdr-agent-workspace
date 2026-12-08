# SEC-C-SHORT-INFLATE — C (HdrHistogram_c): C3

Status: **ISSUE FILED** — HdrHistogram/HdrHistogram_c issue #189 (created 2026-12-08 from the security breaker review).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — C3, severity LOW (MSan-class).

## Finding

Dense `hdr_decode_compressed_v0/v1/v2` call `inflate(Z_SYNC_FLUSH)` into the stack encoding_flyweight and only check `== Z_OK`, not `strm.avail_out == 0`: a stream that inflates short leaves cookie/fields indeterminate (reads uninitialised stack). The packed decoder already has the `avail_out != 0` check.

## Evidence

Code inspection at local 489c541 (src/hdr_histogram_log.c); packed counterpart hdr_packed_histogram.c has the check — copy it. MSan would flag; no crash observed.

## Affected versions

All C versions with the dense log codec incl. 0.12.1.

## Planned fix

Add `if (strm.avail_out != 0) { fail HDR_INFLATE_FAIL; }` after the first inflate in v0/v1/v2, matching hdr_packed_decode_compressed.

## Files

HdrHistogram_c/src/hdr_histogram_log.c

## Tests

Test: compressed stream that ends after 10 bytes of the encoding header -> HDR_INFLATE_FAIL (not cookie-mismatch on garbage); MSan build of the decode tests.

## Gates and rules

Same C gates as above.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
