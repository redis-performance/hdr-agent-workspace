# SEC-GO-ZIPBOMB-BOUND — Go (hdrhistogram-go): G3

Status: **HdrHistogram/hdrhistogram-go issue #121** (https://github.com/HdrHistogram/hdrhistogram-go/issues/121).
Finding source: [../SECURITY-BREAKER-REVIEW-2026-12-08/README.md](../SECURITY-BREAKER-REVIEW-2026-12-08/README.md) and [../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md](../SECURITY-BREAKER-REVIEW-2026-12-08/JAVA.md) — G3, severity HIGH (memory DoS).

## Finding

`decodeCompressedFormat` (hdr_encoding.go:177) and `decodePackedCompressed` (packed_encoding.go:128) call `io.ReadAll(z)` with no cap before any header validation. Measured: 171 KB wire -> 64 MiB buffered (158 MiB heap with regrowth); scales linearly, ~1 MB wire -> multi-GB. C caps inflation at 9*counts_len; Rust at u32 payload_len.

## Evidence

poc/poc_go_zipbomb.go — verified at master 01939f5.

## Affected versions

Go v1.4.0 through master 01939f5 (verified).

## Planned fix

Wrap the zlib reader in io.LimitReader: inflate the 40-byte header first (bounded), derive countsLen from low/high/sig, then cap the remaining payload at MAX_BYTES_LEB128*countsLen (mirror C). Reject if the stream exceeds the cap. Also fix `int32(len(dec))` wrap for >2 GiB decompressed (check len before narrowing).

## Files

hdrhistogram-go/hdr_encoding.go, hdrhistogram-go/packed_encoding.go

## Tests

Test: a zlib stream expanding past the cap errors out with bounded allocation (measure with testing.AllocsPerRun or a runtime.MemStats assertion); valid histograms still round-trip; fuzz seeds.

## Gates and rules

Same as SEC-GO-MININT64-ZERORUN; can ship in the same PR or separately — user decides.

Standing rules (AGENTS.md): check open PRs/issues/fix-branches upstream before
raising anything; never merge — the user merges (Go has the scoped exception in
`.workspace-memory/go-pr-merge-authority.md`); no PRs/issues/comments to
nodejs/node, valkey-io/*, dragonflydb/* (not relevant here — these are
HdrHistogram/* repos); no force-push; explicit PR numbers to `gh`; British
spelling; terse comments; public repo — no secrets/hostnames. For every
behaviour change, map what the other ports do and put affected versions in the
PR (method: `experiments/C-PORT-PARITY-2026-10-16/README.md`).
