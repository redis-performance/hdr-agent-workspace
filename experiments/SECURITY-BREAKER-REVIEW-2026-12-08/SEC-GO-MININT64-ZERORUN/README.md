# SEC-GO-MININT64-ZERORUN — Go (hdrhistogram-go): G1 + G2

Status: **HdrHistogram/hdrhistogram-go issue #120** (https://github.com/HdrHistogram/hdrhistogram-go/issues/120).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — G1 + G2, severity HIGH (panic) / MEDIUM (silent mis-decode).

## Finding

Crafted V2 payload with a 9xFF zigzag Long.MinInt64 zero-run: `zerosCount = -count` overflows, the `zerosCount > len-dstIndex` guard passes (negative), dstIndex wraps to MinInt64; dense `Decode` then panics in `setCountAtIndex` (`index out of range [-9223372036854775808]`), packed `DecodePacked` silently stores the next count at index 0 (int32(MinInt64)==0) and returns err=nil.

## Evidence

poc/poc_go_decode.go — verified at submodule master 01939f5 (post-v1.4.0): Decode PANIC on payload `ff*9 + 02`; DecodePacked err=nil total=1/5. C rejects the same payload (`value <= INT32_MIN` -> HDR_TRAILING_ZEROS_INVALID).

## Affected versions

Go v1.4.0 (687f303) through master 01939f5 (verified); dense path likely older — confirm against tags when opening the PR.

## Planned fix

In both `fillCountsArrayFromSourceBuffer` (hdr_encoding.go) and `fillSparseFromPayload` (packed_encoding.go): reject `count == math.MinInt64` before `-count` (mirror the C guard), and keep the dstIndex bounds check. Single small PR.

## Files

hdrhistogram-go/hdr_encoding.go, hdrhistogram-go/packed_encoding.go

## Tests

Regression tests: the 9xFF payloads (dense+packed) must return an error, never panic; add them as fuzz seeds to hdr_encoding_fuzz_test.go / packed_fuzz_test.go; run the existing fuzz targets briefly.

## Gates and rules

Go repo: open PR from fcostaoliveira fork; 4 review agents must agree MERGE-READY + green CI before merge (scoped Go authority per .workspace-memory/go-pr-merge-authority.md). No force-push; explicit PR numbers to gh.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
