# Security breaker review — HdrHistogram ports, 2026-12-08

Lens: attacker-controlled input to a metrics library. Scope: the decode/parse
surfaces of all four ports in this workspace, plus the write/read APIs reachable
with hostile in-memory state (a histogram built by a decode). Read-only review;
PoCs were run locally (C builds/sanitizers are allowed locally for C PR work per
`.workspace-memory/local-ci-allowed-c-prs.md`; the Go PoC is a plain `go run`
against the submodule via a `replace` directive).

Bases reviewed: C submodule checkout `489c541` (packed-histogram branch; the
decode hardening there matches upstream 0.12.x — spot-checked against the
merged fixes listed below), Go `01939f5` (post-v1.4.0 master), Rust fork master,
Java upstream `HdrHistogram/HdrHistogram` `de84b0a` (2.2.3-SNAPSHOT) — see
[JAVA.md](JAVA.md) for the Java findings (J1–J5, all PoC-reproduced) and the
four-port API/error parity table.
Open upstream issues/PRs were checked first (C: #132 #124 #95 #39; Go: #118 #32
#28 #24, PR #119 #23; Rust: #38 #92 #41 …) — none cover the findings below, so
none of these are duplicates of in-flight work. Nothing was filed upstream; per
the standing rules the user decides what to raise.

## Attack surface map

| Surface | C | Go | Rust |
|---|---|---|---|
| Compressed V2 decode (zlib + zigzag LEB128 payload) | `hdr_decode_compressed_v2` (hdr_histogram_log.c) | `Decode` → `decodeCompressedFormat` (hdr_encoding.go) | `deser_v2_compressed` (deserializer.rs) |
| V0/V1 legacy decode | `hdr_decode_compressed_v0/v1` | not supported | not supported |
| Packed (sparse) decode | `hdr_packed_decode_compressed` | `DecodePacked` → `decodePackedCompressed` (packed_encoding.go) | packed.rs |
| Base64 wrapper | `hdr_base64_decode` (hdr_encoding.c) | `base64.StdEncoding` (stdlib) | n/a |
| Log file reader (lines, tags, timestamps) | `hdr_log_read_entry` (hdr_histogram_log.c) | `log_reader.go` (`ReadString`) | interval_log |
| Histogram config from the wire (low/high/sig) | `hdr_init` via decode | `New` via decode | `new_with_bounds` via decode |
| Queries on a hostile histogram (total_count near INT64_MAX) | `hdr_value_at_percentile(s)` | `ValueAtQuantile…` | `value_at_percentile` |

## Findings

### G1 — Go `Decode` panics (DoS) on a 10-byte crafted payload — HIGH

`fillCountsArrayFromSourceBuffer` (hdr_encoding.go:218): a zero-run of
`math.MinInt64` (9 bytes `ff ff ff ff ff ff ff ff ff`) makes `zerosCount = -count`
overflow back to `MinInt64` (negative), so the guard
`zerosCount > len(counts)-dstIndex` passes, `dstIndex` wraps to `MinInt64`, and
the next positive count passes `dstIndex >= len(counts)` (negative) and reaches
`setCountAtIndex(int(MinInt64))` → `h.counts[idx]` → **panic: index out of
range [-9223372036854775808]**. Any service that calls `Decode` on untrusted
bytes (log shipping, RPC) crashes unless it recovers.

Verified (`poc/poc_go_decode.go`, run against the submodule):

```
--- A: 9xFF (MinInt64 zero-run) then +1 (payload ff … ff 02)
  Decode PANIC: runtime error: index out of range [-9223372036854775808]
--- D: 9xFF then +5 (payload ff … ff 0a)
  Decode PANIC: runtime error: index out of range [-9223372036854775808]
```

The C decoder guards exactly this (`value <= INT32_MIN` →
`HDR_TRAILING_ZEROS_INVALID` before negating); the Go port lost that guard.
Fix: reject `count == math.MinInt64` before `-count` (or use
`zerosCount = -(count + 1) + 1` style checked negation), in both
`fillCountsArrayFromSourceBuffer` and `fillSparseFromPayload`. Regression test:
the payload above must return an error, not panic.

### G2 — Go `DecodePacked` silently mis-decodes the same payload — MEDIUM

Same root cause in `fillSparseFromPayload` (packed_encoding.go:161): with the
9×`ff` zero-run followed by `+5`, `DecodePacked` returns **err=nil, total=5** —
`int32(MinInt64)` truncates to `0`, so the count lands at index 0. Verified:

```
  DecodePacked: err=<nil> total=5
```

A corrupt blob is accepted as a valid histogram with counts at the wrong
bucket. Same fix as G1.

### G3 — Go unbounded decompression (zip bomb) in `Decode`/`DecodePacked` — HIGH

`decodeCompressedFormat` (hdr_encoding.go:177) and `decodePackedCompressed`
(packed_encoding.go:128) do `io.ReadAll(z)` with **no size cap** before any
header validation. The C port caps inflation with `avail_out` bounded by
`9*counts_len`; Go has no equivalent (`io.LimitReader` unused).

Verified (`poc/poc_go_zipbomb.go`): 171,428 base64 bytes on the wire → 64 MiB
fully buffered (heap grew 158 MiB incl. `ReadAll` regrowth) in 97 ms before the
cookie check rejected it. Scales linearly: ~1 MB on the wire → multi-GB heap.
Fix: wrap the zlib reader in `io.LimitReader` with a cap derived from the
declared geometry (e.g. read the 40-byte header first via a limited reader,
then cap the rest at `9*countsLen`), or stream-decode with a bounded buffer.

### C1 — C UB: float→int64 cast overflow in `hdr_value_at_percentile(s)` — MEDIUM

`hdr_histogram.c:879` (and the batch loop at ~890):
`(int64_t)(((requested_percentile / 100) * h->total_count) + 0.5)` is UB when
the double exceeds INT64_MAX. Reachable with a crafted *decoded* histogram
(`hdr_reset_internal_counters_checked` accepts total_count up to INT64_MAX) or
plain `hdr_record_values(h, 1, INT64_MAX-1)` + p100. UBSan (gcc 15, -O0,
`-fsanitize=float-cast-overflow`):

```
hdr_histogram.c:879:68: runtime error: 9.22337e+18 is outside the range of
representable values of type 'long int'
```

(`poc/poc_c_ubsan.c`; note gcc -O1 folds the check away — UB is still UB.)
Already noted as unfiled in the Codex handoff. Fix: clamp in double space
before the cast (the `hdr_value_at_percentiles` rank helper from #184 already
avoids float-cast UB — reuse that pattern), add a regression test with
total_count = INT64_MAX-1.

### C2 — C `hdr_base64_decode` ignores `from_base_64`'s EINVAL — LOW

Invalid characters (e.g. `!!!!`) return rc=0 and garbage bytes; the
`EINVAL << shift` in `hdr_base64_decode_block` is standards-level UB (both gcc
and clang fold it to an unsigned shift in practice — no trap observed, but no
error either). A corrupt log line therefore reaches the decompressor instead
of being rejected at base64. Fix: check each `from_base_64` result and return
`-EINVAL`.

### C3 — C dense v0/v1/v2 decode: short first inflate reads indeterminate stack — LOW

`hdr_decode_compressed_v0/v1/v2` call `inflate(Z_SYNC_FLUSH)` into the stack
`encoding_flyweight` and only check `== Z_OK`, not `strm.avail_out == 0`. A
stream that inflates short leaves the cookie/fields indeterminate (MSan-class
read; the packed decoder `hdr_packed_decode_compressed` already has the
`avail_out != 0` check — copy it to the three dense decoders).

### C4 — C allocation amplification from a tiny header — INFO (bounded)

A ~30-byte compressed header with sig=5, highest=INT64_MAX drives
`hdr_init`'s counts alloc (~50–67 MB) plus the counts_array (~9×counts_len ≈
75 MB) per entry; payload length is bounded (`9*counts_len`, the decompression
bomb is capped) but the amplification is ~10⁶× per entry and a log file can
repeat it. Consider a configurable ceiling or lazy allocation. Bounded DoS,
already commented in code.

### C5 — misc LOW/INFO

- `hdr_log_read_entry` grows the base64 line buffer by doubling with no cap
  (bounded only by file size); `read_ahead_timestamp`'s `nsec * nsec_multipler`
  is signed-overflow UB on platforms with 32-bit `long` (Windows/32-bit).
- Concurrency: plain reads of `total_count`/`min`/`max` race with the `_atomic`
  record path (TSAN-visible, noted on #166); 32-bit Windows torn 64-bit
  load/store was fixed in #168 — do not re-raise.

### R1 — Rust `deser_v2` allocates up to 4 GiB from a u32 header — LOW

deserializer.rs: `payload_buf.resize(payload_len, 0)` with attacker-controlled
u32 payload_len (≤ 4 GiB), and in the compressed path the *decompressed*
size is bounded only by the inner header. Memory-safe (no `unsafe` in
deserializer/core/packed; decode loop uses `checked_add`; zigzag is
wrap-safe), but a small input can force a 4 GiB allocation. Suggest a cap
derived from the histogram geometry like the C port.

## Already hardened — do not re-raise

C: negative V0/V1 decoded counts rejected (#162); import total_count overflow
rejected (#159); `normalizing_index_offset` reduced mod counts_len on decode;
V1 `counts_limit ≤ counts_len` before the `counts_limit*word_size` alloc; V2
payload capped at `MAX_BYTES_LEB128*counts_len` with a 9-byte LEB128 pad;
word_size==1 rejected on V0/V1 (LEB128 lookahead over-read); zigzag zero-run
bounds checks incl. the `INT32_MIN` negation guard; `hdr_timespec_from_double`
isfinite/range guards (#154/#161); bucket-config rejects (lowest<1, sig∉[1,5],
lowest > highest/2, shift > 61). Go: length/cookie/payload-length checks in
`Decode`/`DecodePacked`, zero-run and index guards in the fill loops (except
the MinInt64 case, G1/G2), `Tag=` without comma skipped. Rust: checked
arithmetic in the decode loop, cookie/version gates, `int_double_ratio != 1.0`
rejected.

## Cross-port parity notes for any fix PR

- Affected versions must be stated from tag source (see
  `experiments/C-PORT-PARITY-2026-10-16/README.md`).
- NaN percentile: C clamps NaN→100.0 (`NaN < 100.0` is false); Java/Go/Rust map
  NaN to the first bucket — pre-existing divergence, separate behaviour-change
  PR if aligned.
- Go `New` clamps invalid low/sig instead of rejecting like C `hdr_init` —
  decode paths therefore never fail on bad geometry in Go, they clamp. Worth
  aligning when G1/G2 are fixed.

## Suggested next steps (user's call — nothing filed)

Each item now has its own experiment directory — see [WORK-ITEMS.md](WORK-ITEMS.md):

1. Go: fix G1+G2 (one guard, two fill loops) + regression tests; fix G3 with a
   bounded reader. Single PR, fuzz corpus already exists
   (`hdr_encoding_fuzz_test.go`, `packed_fuzz_test.go` — add the 9×`ff` seeds).
2. C: fix C1 (clamp before cast) + test; C2 (check from_base_64); C3
   (avail_out check). Small, independent PRs.
3. Rust: R1 cap. Optional.

## Consumer impact — Redis (checked 2026-12-08 against redis/redis main)

Redis vendors a **core-only** flattened copy: `deps/hdr_histogram/` ships
`hdr_histogram.c`, `hdr_histogram.h`, `hdr_redis_malloc.h` only — no
`hdr_histogram_log.c`, no `hdr_encoding.c`, no packed. `grep` over `src/` shows
no `hdr_decode*` / `hdr_log_read` / `hdr_base64*` / `hdr_packed*` calls; the
one `hdr_iter_log_init` (latency.c:456) is the *logarithmic iterator*, not a
log decoder. The server builds its latency histogram in-process:
`updateCommandLatencyHistogram` (server.c:4015) clamps the measured duration to
[1, 1e9] and calls `hdr_init(1, 1000000000, 2)` (~2,944 counts ≈ 23 KB, fixed)
+ `hdr_record_value` per sampled command; `INFO latencystats` reads via
`hdr_value_at_percentiles` (server.c:6453), redis-cli/benchmark via
`hdr_value_at_percentile`.

So of the four C findings:

- **C2, C3 — not present in Redis at all**: base64/inflate code is not vendored,
  no decode call exists. Zero impact. (Valkey is the same shape.)
- **C4 — unreachable**: the decode-driven allocation amplification needs a
  decode; Redis never decodes, and its `hdr_init` geometry is a constant ~23 KB.
- **C1 — the only Redis-reachable API** (`hdr_value_at_percentile(s)`), but the
  UB cast needs `total_count` ≈ 2^63; Redis adds 1 per event with percentiles
  from a fixed constant list, so it is not practically triggerable (and the
  percentile argument is never network-controlled in the server). Still worth
  fixing upstream for consumers that decode untrusted blobs (memtier logs etc.);
  Redis picks it up on the next vendor refresh.
