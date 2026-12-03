# Experiments — hdr-agent-workspace

Append-only log of every HdrHistogram_c optimization experiment, accepted or rejected.
One `## EXP-NNN` entry per experiment (copy `TEMPLATE.md`). `SUMMARY.md` is the status
source of truth; keep `README.md` counts in sync.

`EXP-NNN` is the maintainers' series (also `M6-NNN`, `GO-EXP-NNN`, `RUST-EXP-NNN`); take the next
free number after checking this file and the folders beside it. Participants and outside
contributors use `EXP-<initials>-NN` and append at the end
([docs/PARTICIPANTS.md](../docs/PARTICIPANTS.md)).

Rejections are valuable — log them and add the reason to "Known Non-Starters" in
`.claude/program.md`.

---

## Prior art (pre-workspace, on the fork — context, not workspace experiments)

These landed before this workspace was formalized, via `fcostaoliveira/HdrHistogram_c`
PRs to `HdrHistogram/HdrHistogram_c`. They are the baseline this workspace builds on:

- **PR #134** (MERGED) — AVX2 vectorized prefix-sum in the percentile scan (read path).
- **PR #135** (MERGED) — bypass `normalize_index` in the record hot path when offset==0 (write path).
- **PR #136** (MERGED) — single unsigned bounds check replacing two signed comparisons (write path).
- **PR #133** (CLOSED → maintainer re-applied) — guarded stores in `update_min_max`; landed as the maintainer's style variant.
- **PR #137** (OPEN) — portable block-summed percentile scan dropping the AVX2 dispatch + single-pass `hdr_value_at_percentiles`; self-review restored the offset-aware fallback + uint64 hardening.

See `.workspace-memory/hdr-upstream-prs.md` for the full lineage.

---

<!-- New experiments below this line -->

## EXP-001 — 2026-07-01 — Fuse counts_index_for (algebraic cancel of sub_bucket_half_count)

**Target path**: write
**Tier / Technique**: Tier 1 — 1a. Fuse + algebraically simplify `counts_index_for`
**Hypothesis**: `counts_index_for` chains `get_bucket_index`→`get_sub_bucket_index`→`counts_index`;
the compiler cannot cancel the `((bucket_index+1)<<shcm)` / `- sub_bucket_half_count` terms because
`sub_bucket_half_count` and `sub_bucket_half_count_magnitude` are independent struct fields. Manually
fusing to `(bucket_index << shcm) + (value >> (bucket_index + unit_magnitude))` removes one struct
load + an add/sub per record and should raise `hdr_record_value` ops/sec.
**Files changed**: `HdrHistogram_c/src/hdr_histogram.c` — rewrote `counts_index_for`, removed now-unused `counts_index` (+9/−15)
**Atomic twin**: n/a — `counts_index_for` is shared by both the plain and atomic record paths (single function)

### Step 1: Benchmark — gnr1 (Granite Rapids), core-pinned, same-session base(HEAD) vs patch
| Path  | Compiler | Base (median50)   | Patch (median50)  | Δ%     |
|-------|----------|-------------------|-------------------|--------|
| write | gcc      | 431,052,877 ops/s | 456,554,506 ops/s | **+5.9%** |
| write | clang    | 474,476,845 ops/s | 417,061,748 ops/s | **−12.1%** |
| read  | gcc      | 0.24 Mq/s         | 0.24 Mq/s         | 0% (unchanged) |
| read  | clang    | 0.36 Mq/s         | 0.36 Mq/s         | 0% (unchanged) |

Base vs patch measured back-to-back on the same box/session. clang patch spread (min 410M / max 425M)
sits entirely below clang base (min 473M) — the regression is well outside noise.

### Correctness
- ctest: PASS (5/5) — local + gnr1, both compilers
- ASan/UBSan: PASS (0 fails; pre-existing LeakSanitizer test-harness leaks are unrelated — the change allocates nothing)
- `HDR_LOG_REQUIRED=DISABLED` build: PASS
- Read-path `sink` byte-identical base vs patch on both compilers (17401860284404480) → index computation provably unchanged.

### Adversarial review (review-hdrhistogram)
- A1 offset-aware ✅ N/A · A2 atomic-twin ✅ (shared fn) · A3 bounds/overflow ✅ (int32, same magnitude)
  · A4 no-new-signed-shift ✅ (identical shift idioms to the code it replaces) · A6 codec ✅ (bit-identical)
- Verdict: correctness MERGE-READY, but **fails the two-step benchmark gate** (portable regression).

**Decision**: **REJECT**
**Reason**: Correct and +5.9% on gcc, but −12.1% on clang. clang already optimized the original helper
chain better; the manual fusion fights its scheduler. A >1% regression on the other toolchain
disqualifies a portable change. A `__GNUC__ && !__clang__`-gated variant would be a marginal
gcc-only micro-opt — not worth the portability cost for an upstream PR (maintainer favors clean,
portable, single-purpose diffs). See Known Non-Starters in `.claude/program.md`.
**Upstream**: none (held — reject).

## EXP-002 — 2026-07-01 — Widen AVX2 percentile scan to 16 int64/iter (vector accumulator)

**Target path**: read (picked per profile — read path is 99.7% in `get_value_from_idx_up_to_count_avx2`; see `EXP-002/profile-results/`)
**Tier / Technique**: Tier 5 — dense counts[] read scan (AVX2 micro-opt, distinct from the open #137 portable rewrite)
**Hypothesis**: the AVX2 scan summed 4 int64/iter and did a horizontal reduction + two
`_mm_extract_epi64` (vector→GPR) + the target-cross branch every 4 elements. Accumulating
16 int64/iter (4×256-bit loads) in a vector register and reducing to a scalar block sum once
per 16 makes the expensive extracts + branch run 4× less often, raising `hdr_value_at_percentile`
throughput while the vector adds pipeline on the load/ALU ports.
**Files changed**: `HdrHistogram_c/src/hdr_histogram.c` — `get_value_from_idx_up_to_count_avx2` (+15/−7)
**Atomic twin**: n/a (read path)

### Step 1: Benchmark — clx1 (Cascade Lake, Xeon Gold 6248), core-pinned, same-session base(HEAD) vs patch
| Path  | Compiler | Base            | Patch           | Δ%       |
|-------|----------|-----------------|-----------------|----------|
| read  | gcc      | 0.16 Mq/s       | 0.38 Mq/s       | **+137%** |
| read  | clang    | 0.18 Mq/s       | 0.44 Mq/s       | **+144%** |
| write | gcc      | 256,760,806     | 240,722,258     | −6.2% (noise) |
| write | clang    | 312,904,299     | 311,926,661     | −0.3% (flat) |

The write path is **byte-identical** between base and patch (the diff touches only the read AVX2
scan), so the gcc write −6.2% is measurement noise on the shared clx1 box — corroborated by clang
write being flat. Read throughput is 2.4× on **both** compilers.

### Correctness
- Read-path `sink` byte-identical base vs patch on both compilers (17401860284404480) → percentile results provably unchanged.
- ctest: PASS (5/5) — local + clx1 (gcc & clang)
- ASan/UBSan: PASS (loads in-bounds: `idx < counts_len & ~15` ⇒ `idx+15 < counts_len`; leaks pre-existing)
- `HDR_LOG_REQUIRED=DISABLED` build: PASS

### Adversarial review (review-hdrhistogram)
- A1 offset-aware: ⚠️ **pre-existing** — the AVX2 (and scalar) scan reads `h->counts[idx]` directly and
  does not honor `normalizing_index_offset` (latent since #134). This patch does **not** introduce or
  worsen it (base has the same behavior). The correctness fix is the open PR #137's domain.
- A3 bounds/overflow: ✅ uint64 chunk-sum hardening preserved; loads in bounds
- A4 signed shift ✅ n/a · A6 codec ✅ n/a
- Portability: ✅ AVX2-gated (`target("avx2")`), scalar fallback intact, MSVC uses scalar path
- Verdict: MERGE-READY for the AVX2 speedup itself; **upstream HELD** pending #137's direction (if the
  maintainer takes #137's portable scalar block-sum the AVX2 path is removed; if AVX2 stays, offer this
  widening on top). Candidate EXP-003: head-to-head widened-AVX2 vs #137 portable block-sum.

**Decision**: **ACCEPT** (workspace) — read +137%/+144%, correctness identical, write untouched.
Submodule branch `perf/avx2-percentile-scan-widen16` @ 673d52e.
**Upstream**: **PR #138** opened to HdrHistogram/HdrHistogram_c (2026-07-01) — https://github.com/HdrHistogram/HdrHistogram_c/pull/138 — with the clx1 same-session benchmark table + repro; body notes the #137 relationship (offer to re-target if the portable scalar path is preferred).

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## EXP-003 — 2026-07-01 — Software prefetch counts[] ahead in the widened AVX2 scan

**Target path**: read (re-profile after EXP-002: still 99.4% in `get_value_from_idx_up_to_count_avx2`; the compute headroom is gone, so what's left is memory-load latency over the ~10s-of-KB `counts[]` scan)
**Tier / Technique**: Tier 5 / memory — `_mm_prefetch(&counts[idx+64], _MM_HINT_T0)` (512 B / 4 iterations ahead)
**Hypothesis**: the widened scan (EXP-002) is now load-latency-bound streaming `counts[]`; an explicit T0 prefetch a few iterations ahead should hide L2/L3 latency and raise read throughput.
**Files changed**: `HdrHistogram_c/src/hdr_histogram.c` — one prefetch in the 16-wide loop (+4)
**Atomic twin**: n/a (read path)

### Step 1: Benchmark — clx1 (Cascade Lake), core-pinned, incremental A/B over EXP-002 base
| Path  | Compiler | Base (EXP-002)          | Patch (+prefetch)        | Δ          |
|-------|----------|-------------------------|--------------------------|------------|
| read  | gcc      | 0.37 mean / 0.37 best   | **0.40 mean / 0.41 best**| **+8% / +11%** |
| read  | clang    | 0.43 mean / 0.44 best   | 0.43 mean / 0.43 best    | flat (−1 LSD) |
| write | gcc/clang | (noise)                | (noise)                  | write untouched |

### Correctness
- Read `sink` byte-identical base vs patch on both compilers → percentile results unchanged.
- ctest 5/5 (gcc & clang). Prefetch is a non-faulting hint (no bounds/UB concern; ASan does not instrument it).

### Adversarial review (review-hdrhistogram)
- A1–A6: ✅ (hint only; no `counts[]` semantics changed). Portability ✅ (inside the AVX2-gated block; `_mm_prefetch` is an SSE intrinsic already available there).

**Decision**: **PARK**
**Reason**: gcc read +8% is real, but clang is **flat within the bench's 0.01 Mq/s output resolution**
(means equal; the single-LSD "−2.3%" on best is unresolvable at this precision). The prefetch distance
(64) is one untuned guess and prefetch tuning is inherently microarchitecture-specific. Not a clean,
portable win to layer on the already-PR'd EXP-002 tip. **Follow-ups before accept/PR**: (1) measure the
read path at finer resolution (more iters / higher-precision timer) to resolve the clang result;
(2) sweep the prefetch distance; (3) confirm on a second microarchitecture (e.g. Granite Rapids).
**Upstream**: none (parked — tip stays at EXP-002 @ 673d52e / PR #138).

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## EXP-004 — 2026-07-01 — Cross-µarch validation of the counts[] prefetch (promotes EXP-003)

**Target path**: read
**What**: EXP-003 (SW prefetch in the widened AVX2 scan) was parked because clang looked flat at
the bench's 0.01 Mq/s resolution on Cascade Lake. This is the second-microarchitecture check on
**gnr1 (Granite Rapids)**, 3 runs per variant (rock-stable, identical to 0.01), reusing the same
`_mm_prefetch(&counts[idx+64], _MM_HINT_T0)` patch.

### Benchmark — gnr1 (Granite Rapids), core-pinned, same-session base(EXP-002) vs +prefetch, 3× each
| Path  | Compiler | Base            | +prefetch       | Δ%     |
|-------|----------|-----------------|-----------------|--------|
| read  | gcc      | 0.52 Mq/s       | 0.56 Mq/s       | **+7.7%** |
| read  | clang    | 0.53 Mq/s       | 0.56 Mq/s       | **+5.7%** |
| write | gcc      | 431,112,433     | 430,597,184     | flat (control) |
| write | clang    | 474,869,334     | 474,917,143     | flat (control) |

### Two-microarchitecture summary
| µarch | gcc read | clang read |
|-------|----------|-----------|
| Cascade Lake (clx1) | +8% | neutral (within 0.01 Mq/s) |
| Granite Rapids (gnr1) | +7.7% | **+5.7%** |

clang **never regresses** (neutral→+5.7%); gcc is consistently ~+8%. Write control is flat on both
µarchs (confirming EXP-002/003's "write −6%" on clx1 was pure noise). Read `sink` byte-identical
everywhere.

### Adversarial review
- Hint-only change; correctness preserved (sink identical). Portability ✅ (inside the AVX2-gated
  block). Passes the two-step gate on **both** µarchs (≥+2% target, no regression on the other).

**Decision**: **ACCEPT** — promotes EXP-003 from PARK. The prefetch is a portable read-path win
across two Intel µarchs and two compilers.
Submodule branch `perf/avx2-scan-prefetch` @ 3e8ae6a (stacked on the #138 widen branch); pointer bumped.
**Upstream**: **[PR #139](https://github.com/HdrHistogram/HdrHistogram_c/pull/139)** opened 2026-07-01 — stacked follow-up on #138 (2 commits; reduces to the one-line prefetch once #138 merges); two-µarch benchmark table in the body.

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## EXP-005 — 2026-07-01 — Prefetch distance sweep (confirms EXP-004's D=64)

**Target path**: read — tuning follow-up to the accepted prefetch (EXP-004).
**What**: swept the prefetch distance on gnr1 (Granite Rapids), gcc+clang, 2× each, over the
widen base (673d52e). Read `hdr_value_at_percentile` throughput (Mq/s):

| distance | gcc | clang |
|----------|-----|-------|
| 0 (no prefetch / control) | 0.52 | 0.53 |
| 32 | 0.54 | 0.53 |
| **64 (current)** | **0.56** | **0.56** |
| 96 | 0.56 | 0.56 |
| 128 | 0.56 | 0.56 |

**Decision**: **CONFIRM — keep D=64** (no code change). 64 is the smallest distance at the
plateau: 32 is too short (barely helps, clang flat), and 96/128 are identical to 64. The accepted
prefetch (EXP-004 / PR #139) is already optimally tuned for this microarchitecture. No update to
the submodule or PR #139.

---

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## Cross-port optimizations (Go / Rust)

## GO-EXP-001 — 2026-07-02 — Flat counts[] scan in ValueAtPercentile

**Port**: hdrhistogram-go (Go v1.2.0). **Target**: read singular.
**Change**: `getValueFromIdxUpToCount` walked the logical bucket/sub-bucket structure (recomputing
indices + value per element). Replaced with a tight prefix-sum scan over the flat `counts[]` array
(which the walk already visited in order) + a one-time flat-index→value decomposition (`valueFromFlatIndex`).
**Benchmark** (gnr1, single core, same-session A/B via race Go driver):
`ValueAtPercentile` **0.0457 → 0.1066 Mq/s = +133%** (21.9 → 9.4 µs/query). Write + ValueAtPercentiles unchanged (controls); `sink` byte-identical.
**Correctness**: `go test ./...` green; sink match.
**Decision**: **ACCEPT**. **Upstream**: [hdrhistogram-go #57](https://github.com/HdrHistogram/hdrhistogram-go/pull/57)
(fork `fcostaoliveira/hdrhistogram-go` branch `perf/flat-scan-value-at-percentile` @ ca1ed92).

## RUST-EXP-001 — 2026-07-02 — Single-pass value_at_percentiles batch API

**Port**: HdrHistogram_rust (7.5.4). **Target**: read batch (new API).
**Change**: added `values_at_quantiles`/`value_at_percentiles` that resolve N percentiles in ONE
scan over `counts[]` (Rust had no batch API → callers did N singular scans). Key detail: the
next target is **hoisted into a local** so the hot loop stays a tight `total += counts[i]; if total
>= next_target` — the same shape as the singular scan.
**Iteration**: v1 (naive `while pos<n && total>=targets[order[pos]]` per element) was *slower* than
7× singular (17.2K vs 24.9K calls/sec) — per-element bookkeeping killed the tight loop. v2 (hoisted
target) fixed it.
**Benchmark** (gnr1, single core, all 7 percentiles per call): 7× `value_at_percentile` 24,896
calls/sec → `value_at_percentiles` **178,326 calls/sec = +616% (7.2×)** (40.2 → 5.6 µs). Write +
singular unchanged; `bsink` byte-identical (sorted + unsorted inputs, incl. 0/100 edges).
**Correctness**: batch == per-quantile results verified; existing paths unchanged.
**Decision**: **ACCEPT**. **Upstream**: [HdrHistogram_rust #138](https://github.com/HdrHistogram/HdrHistogram_rust/pull/138)
(fork `fcostaoliveira/HdrHistogram_rust` branch `perf/value-at-percentiles-batch` @ 96fa8ab).

> **Lesson (both):** the ports' *singular* flat scans are already near-optimal (tight
> `total += counts[i]` loops the compiler vectorizes). Wins come from (a) making a slow path use that
> same tight scan (Go), and (b) doing N percentiles in one such scan — but only if the batch loop stays
> equally tight (Rust v1 vs v2).

## EXP-006 — 2026-07-02 — Single-pass hdr_value_at_percentiles (C batch)

**Target path**: read batch. **Base**: official upstream/main (v0.11.10, 18c7a32) — independent of #138/#139.
**Change**: `hdr_value_at_percentiles` resolved percentiles via a per-bucket `hdr_iter_next` walk.
For `normalizing_index_offset == 0` (common), replaced with a single tight prefix-sum scan over the
flat `counts[]` array (index→value only at crossings). **Offset-aware fallback kept**: decoded/rotated
histograms (offset != 0) still use the normalizing iterator. Ascending-percentile contract preserved.
**Benchmark** (gnr1, single core, all 7 percentiles/call, same-session A/B): `hdr_value_at_percentiles`
**12,357 → 86,403 calls/sec = +599% (7×)** (80.9 → 11.6 µs). Write + singular unchanged (controls).
**Correctness**: ctest 5/5, ASan/UBSan clean, HDR_LOG=DISABLED builds, batch==singular byte-identical,
`bsink` unchanged. **Adversarial review (review-hdrhistogram)**: A1 offset-aware ✅ (the whole point of
the fallback) · A3 bounds/overflow ✅ · MSVC-safe (no intrinsics) ✅. MERGE-READY.
**Decision**: **ACCEPT**. **Upstream**: [HdrHistogram_c #140](https://github.com/HdrHistogram/HdrHistogram_c/pull/140)
(fork branch `perf/single-pass-value-at-percentiles` @ 7c8af3d, base main).

> **Process note**: the first A/B measured base-vs-base — I `git archive HEAD`'d the patch before
> committing it. Always commit (or ship the working tree) before the archive-based A/B.


### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## GO-EXP-002 — 2026-07-02 — Flat counts[] scan in ValueAtPercentiles (Go batch)

**Port**: hdrhistogram-go. **Target**: read batch. **Stacked on #57** (reuses `valueFromFlatIndex`).
**Change**: replaced the per-bucket iterator walk in `ValueAtPercentiles` with a single flat `counts[]`
prefix-sum scan (index→value at crossings only). **Benchmark** (gnr1, single core, all 7/call, A/B vs #57
tip): **14,602 → 58,799 calls/sec = +303% (4×)** (68.5 → 17.0 µs). Write + singular unchanged; `bsink`
byte-identical. **Decision**: **ACCEPT**. **Upstream**: [hdrhistogram-go #58](https://github.com/HdrHistogram/hdrhistogram-go/pull/58)
(stacked on #57; branch `perf/flat-scan-value-at-percentiles-batch` @ 0d3cb6e).

## GO-EXP-003 — 2026-07-02 — Single unsigned bounds check in RecordValues (Go write)

**Port**: hdrhistogram-go. **Target**: write. Port of C #136. Off master (b2087ec), independent of #57/#58.
**Change**: `idx < 0 || int(h.countsLen) <= idx` → `uint(idx) >= uint(h.countsLen)` (one unsigned compare).
**Benchmark** (gnr1, single core, same-session A/B): `RecordValue` **302.2M → 324.0M ops/s = +7.2%**.
Read paths flat (controls); `sink` byte-identical. **Decision**: **ACCEPT** (modest, single-run same-session;
proven-correct C #136 port). **Upstream**: [hdrhistogram-go #59](https://github.com/HdrHistogram/hdrhistogram-go/pull/59)
(branch `perf/unsigned-bounds-check` @ 26c433e).

## GO-EXP-004 — 2026-07-02 — Round 2: range loops to elide bounds checks (Go read)

**Port**: hdrhistogram-go (on merged master 22a1b78). **Target**: read (singular + batch).
**Change**: both flat `counts[]` scans (getValueFromIdxUpToCount + ValueAtPercentiles) iterated with an
int index (`counts[idx]` bounds-checked every element). Switched to `for idx, c := range h.counts` so
Go elides the per-element bounds check. **Benchmark** (gnr1, single core, A/B vs master):
- `ValueAtPercentile` **0.1067 → 0.1833 Mq/s = +71.8%** (9.4 → 5.5 µs) — Go singular now BEATS Rust (0.174).
- `ValueAtPercentiles` batch **58,779 → 70,237 calls/s = +19.5%**.
- write flat (control); `sink`/`bsink` byte-identical.
**Decision**: **ACCEPT**. **Upstream**: [hdrhistogram-go #62](https://github.com/HdrHistogram/hdrhistogram-go/pull/62)
(branch `perf/scan-bounds-check-elim` @ 0656725). Bounds-check elimination was Go's dominant scalar-scan cost.

## EXP-PACKED-READ (packed percentile read-path optimization loop)

Baseline vs optimized packed read (config 1,1e9,2, same box), D=223..594:
- iter1 width-specialized scan (hoist count-width switch out of the per-bucket loop): singular+plural ~20-25% faster. No semantic change.
- iter2 single-pass plural (sort tiny target array, one sparse scan, register-held current target): value_at_percentiles ~2.3-3x faster than baseline (wide: ~1950->~650 ns). Closes gap to optimized dense plural from ~3.3-4.5x to ~1.3-2x. Order-agnostic (added test_plural_single_pass_order). 24 tests green under ASan+UBSan+float-cast-overflow.
- Landed on PR #150 branch (73125fc, bb48e3b).

### write-path (record) — profiled + 3 non-starters (2026-08-22)
- Ablation: counts_index_for (geometry) only 3.8 ns; the O(log D) lower_bound binary search is ~90% of record cost (~90-118 ns). Load-latency-bound dependent chain, NOT branch misprediction.
- REJECT branchless lower_bound (cmov): <2% (confirms not mispredict-bound).
- REJECT last-hit position cache: regresses both IID (+3ns) and correlated (+6ns) — even autocorrelated latency moves to ADJACENT buckets, so exact-same-bucket repeats are rare; probe is net overhead.
- REJECT prefetch grandchildren in search: IID -36% (cache-cold win) but correlated +10% REGRESSION (wasted prefetches when the small working set is already hot). Realistic latency is autocorrelated -> the hot case dominates -> net loss.
- Conclusion: record path is near its floor for a sorted-vector structure; further gains need a different layout (Eytzinger/hash) that trades away the read/insert/memory properties — out of scope for a memory feature.

### read-path iter5+iter6 — blocked prefix-sum (ACCEPTED)
- iter5: blocked prefix-sum for single value_at_percentile (widths 1/2/4, 16-bucket block skip; width8 scalar). ~3x faster single (D=594 ~620->205ns). 24 tests + oracle clean.
- iter6: same blocking for the plural single-pass scan. ~2.6-3x faster plural (D=594 ~890->280ns). Verified 410k checks / 20k random histos (all widths, D=1..3000, adversarial pcts) bit-for-bit vs singular oracle, strict san.
- RESULT: packed read now FASTER than optimized dense #141 for sparse pops (single 0.40-0.66x, batch 0.52-0.77x of dense) — packed scans only D populated buckets vs dense full counts_len. Landed 8b1fe1d, f58401c on PR #150.
- REJECT linear-scan lower_bound (counting, thresh 1024): O(n) scan did not auto-vectorize at -O2 -> catastrophic for larger D (D=594 132->518ns); break-even at tiny D; realistic correlated case unchanged (91->92ns). 4th write reject — record path confirmed near-floor for the realistic (cache-hot correlated) case (~91ns); search tweaks only help unrealistic cache-cold IID.

### encode/decode + width-8 — no headroom (loop wind-down 2026-08-22)
- encode: hdr_packed_encode_compressed ~86-100us, zlib deflate dominates; packed==dense (0.98-1.01x). Packed-specific varint/RLE streaming is a tiny fraction -> no >=2% win without changing compression (must stay V2-identical). NO-WIN.
- decode: symmetric (uncompress dominates). NO-WIN.
- width-8 read blocking: NON-VIABLE — a width-8 bucket holds up to 2^63, so a block sum can overflow int64; the per-element saturation that prevents block-skip IS the cost. Must stay scalar.
- LOOP STOPPED: 3 consecutive no-wins. Optimization space exhausted.

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## Packed optimization loop — FINAL SUMMARY
ACCEPTED (all on PR #150): read width-specialized scan (+20-25%), single-pass plural (~2.3-3x), blocked prefix-sum single (~3x) + plural (~2.6-3x). Net: packed read went from 3.3-4.5x SLOWER than optimized dense#141 to 1.3-2.5x FASTER (single 0.40-0.66x, batch 0.52-0.77x of dense) for sparse pops.
REJECTED write: branchless-search, last-hit-cache, prefetch, linear-scan (record near-floor ~91ns realistic; search is inherent dependent-load chain).
NO-WIN: encode/decode (zlib-bound), width-8 blocking (non-viable).

## CI triage + fuzz-driven fixes (2026-09-14) — PRs #152, #153
Not perf experiments; two red-CI investigations on upstream `main` (e831736).

**#152 — cmake.org is 503.** The `main` push run for the #145 merge failed on
`build (linux, Debug, x64, minimal, ON)` in *Install dependencies*, before compiling:
`wget https://cmake.org/files/...` → "Unable to establish SSL connection" after a 2-min
stall. Verified from here that cmake.org returns **503 for both** pinned versions (3.12.4
and 3.17.3) while the Kitware GitHub release assets return 200 — so every linux leg was
exposed, not just `minimal`. Fix retargets the identical tarballs at the release assets,
adds wget retries, drops `--no-check-certificate`. Proved the step's whole sequence
locally: download + `tar --strip-components 1` + `cmake/ctest/cpack --version` match for
both versions. #152's own linux legs came up green upstream, and #153's red legs are this
same 503 — good independent confirmation.

**#153 — `read_ahead_timestamp` signed overflow.** The weekly `ClusterFuzzLite batch
fuzzing` workflow had failed **8 consecutive runs since 2026-07-27** on
`hdr_histogram_log.c:1054: signed integer overflow: 2000001000001101196 * 10 ... type
'long'`. Both the seconds and fraction fields are accumulated digit-by-digit into a `long`
with no bound, reachable from `hdr_log_read` on any untrusted `.hlog`. Reproduced locally
at the same line before touching the fix.
- seconds: reject at an exact `LONG_MAX` guard instead of wrapping (a 20-digit field had
  been silently parsed as `tv_sec=7766279631452241919`).
- fraction: stop at nanosecond resolution — past 9 digits `nsec_multipler` divided to 0,
  which both zeroed `tv_nsec` and let `nsec` grow to overflow. `1.13400000000000000000`
  went `tv_nsec=0` → `134000000`, so the truncation fixed a silent wrong-value bug too.
- Gates: ctest 5/5 ASan+UBSan (`-fno-sanitize-recover=all`), 5/5 gcc+clang RelWithDebInfo,
  4/4 `HDR_LOG_REQUIRED=DISABLED`, warning count identical to `main` (gcc 54 / clang 29),
  reproducer aborts pre-fix and replays clean post-fix, 300s fuzz session clean of the
  timestamp bug. Upstream `sanitizers` job green on the PR.
- Negative control mattered: reverting only the src hunk made the new test abort, proving
  it is a real regression test rather than a passing assertion.

**Still open — `hdr_time.c:92`.** With #153 applied the fuzzer walks one level deeper into
`hdr_timespec_from_double`: `int seconds = (int) value;` is UB for any out-of-`int` StartTime
(`1.40348e+12`, i.e. a millisecond epoch), fed straight from `hdr_log_read_header`'s
`%lf`. Pre-existing, public-API-visible, not covered by any open PR — deliberately left out
of #153 and logged in `.workspace-memory/hdr-upstream-prs.md` as the next candidate. The
weekly fuzzing run stays red until it lands.

### hdr_timespec_from_double (PR #154, 2026-09-14) — the other half of the red fuzzing run
Found by fuzzing on top of #153, not by the CI report. `hdr_log_read_header` passes the
`#[StartTime: %lf` field straight to `hdr_timespec_from_double`, which did
`int seconds = (int) value;` — UB for any out-of-`int` or non-finite double. A millisecond
epoch (1.40348e+12) is enough, so this is a realistic malformed log, not only a hostile one.
The narrow `int` cascaded **three** UB sites: the cast, the `(int) round(...)` of the
resulting huge fraction, and `milliseconds * 1000000`.
- Fix: range-check before converting, bound derived from `sizeof(tv_sec)` (exact, since
  2^(bits-1) is representable as a double) so it holds on LP64 / LLP64 / 32-bit; widen the
  result to tv_sec's real width, which also fixes the 2038 truncation. Non-representable and
  non-finite inputs give a defined 0/0 with both fields always written (the uninitialized-read
  concern from #145's last commit).
- Tooling lesson: gcc's `-fsanitize=undefined` omits `float-cast-overflow`, clang's includes
  it — so gcc and the ClusterFuzzLite clang build report *different lines for the same bug*.
  Reproduce fuzzer UB with clang + float-cast-overflow.
- Gates: 5/5 gcc ASan+UBSan, 5/5 clang ASan+UBSan+float-cast-overflow, 5/5 gcc+clang
  RelWithDebInfo, 4/4 HDR_LOG_REQUIRED=DISABLED, warnings unchanged, original CFL crash
  artifact replays clean. Unit test lives in hdr_histogram_test.c so it runs in the
  logging-disabled legs too.
- Combined #153+#154: 5.68M fuzz execs / 600s, 0 crashes, 0 UB, cov 304 (vs 254 pre-fix).
  That pair should take the weekly batch run green.
- Left out deliberately: the fraction carry that can emit `tv_nsec = 1e9` (malformed but not
  UB; changes currently-accepted outputs). Offered as a follow-up in the PR.

## Upstream merge campaign — 2026-09-15 → 2026-09-18
Not experiments; landing the correctness/security backlog. main went
4a1b1fd -> 20af49a (#147) -> 21e82a6 (#148) -> 1132c65 (#153) -> 1343a18 (#137).

**Merged (5 this window):** #152 cmake.org 503 CI fix; #147 hdr_mean overflow + count
accessor OOB; #148 top-bucket value-range overflow; #153 log timestamp parse overflow;
#137 block-summed scalar scan + offset-safe dispatch.

**#137 was mis-filed in our own notes.** The note here said it "would REMOVE the AVX2 path";
that described an old revision. As merged it KEPT AVX2 and narrowed the dispatch to
`normalizing_index_offset == 0 && __builtin_cpu_supports("avx2")`, rewrote the *scalar*
fallback as a block-summed scan, and added `offset %= counts_len` to V1/V2 decode. Two of its
three parts are correctness/security despite the `perf:` title: AVX2 returned wrong
percentiles for rotated histograms, and an out-of-range decoded offset indexed counts[] OOB.
There was never a #137-vs-#138 fork. Re-read a branch before repeating a note about it.

**New PRs opened:** #155 `hdr_reset_internal_counters` read counts[] by storage index but fed
the winner to `hdr_value_at_index` (logical) -> wrong min/max on any decoded log with a
non-zero offset; rotating storage moved min 1000->43974656, max 100031->3995074559 while
total_count stayed right (rotation-invariant, which is why it hid). Java parity confirmed
against `establishInternalTackingValues` (upstream typo: "Tacking"), which uses the
*normalising* `getCountAtIndex`. #156 `hdr_timespec_from_double` emitted malformed timespecs
(`1.9996`->`{1,1e9}`, `-0.4`->`{0,-4e8}`); floor + carry, value unchanged, only the encoding.
#157 bounds the log seconds field by `sizeof(tv_sec)` instead of LONG_MAX (paulorsousa's
review catch: 32-bit Linux can pair a 32-bit long with a 64-bit time_t, so post-2038
timestamps were rejected).

**Cost of merging into a stack:** every merge conflicted the siblings, because they all add
tests to the same region of `hdr_histogram_test.c` — 4 rounds of re-resolution (#138 twice,
#140, #141, #149, #154, #156). Resolution is `head + <shared function tail> + main`; the tail
varies per hunk and a one-sided hunk is a plain concatenation. A generic auto-splicer silently
duplicated definitions and registrations — resolve each hunk explicitly and verify
`grep -c "^static char\* <name>"` and `grep -c "mu_run_test(<name>)"` are both 1.

**MSVC C4244 bit twice.** `int64_t`->`long` assignment warns on Windows x86 and is INVISIBLE
to an LP64 `-Wconversion` run (same type there). Hit in #154 and again in #157 (twice: the
final store plus a widened `digit` leaking into a neighbouring `long` branch). Fix pattern:
accumulate INTO the destination field so the arithmetic stays in its own type. Verified from
the Windows job log (`gh api .../actions/jobs/<id>/logs | grep C4244`), not inferred.

**Flakes seen:** cmake.org 503 (fixed by #152), and vcpkg's own zlib download failing with
SSL connect error on a Windows leg (not fixable from ci.yml; re-run).

## EXP-007 — 2026-07-03 — Blocked skip-scan for hdr_value_at_percentiles batch

**Target path**: C read batch. **Technique**: sum eight counters per block, skip blocks
that cannot cross the next percentile target, and walk individual counters only in a
crossing block. The offset-aware iterator fallback is unchanged.

On Granite Rapids, single-core interleaved A/B runs improved batch throughput from
86,789 to 203,380 calls/s (**+134.4%, 2.34x**). Singular read throughput stayed at
0.5550 Mq/s and write throughput was flat. `sink` and `bsink` were identical. CTest,
ASan+UBSan, and the blocked-vs-iterator parity test passed; adversarial review returned
MERGE-READY after replacing a test-only `free` with `hdr_close`.

**Decision**: **ACCEPT**. **Upstream**: [HdrHistogram_c #141](https://github.com/HdrHistogram/HdrHistogram_c/pull/141).
Raw results: [`EXP-007/2026-07-03-gnr1-AB.txt`](EXP-007/2026-07-03-gnr1-AB.txt).

### Review round — 2026-09-29

See [the commit-specific C PR audit](PR-REVIEW-2026-09-29/README.md).
Current-head performance/profile gates remain pending; historical measurements
and acceptance counts above are unchanged. Correctness fixes and review comments
are recorded in that round.

## M6-EXP-001 — 2026-09-29 — Four-counter blocked percentile scan on Apple M6

**Target path**: read. **Technique**: sum four adjacent counters and test the cumulative
target once per block; walk individual counters only in the crossing block. Preserve the
offset-aware scalar path for decoded/rotated histograms.

| Path | Build | Base | Patch | Delta |
|------|-------|------|-------|-------|
| read | Apple Clang 21, portable | 0.20 Mq/s mean | 0.22 Mq/s mean | **about +10%** |
| write | Apple Clang 21, portable | 712,463,623 ops/s | 711,589,638 ops/s | -0.12% |
| read | Apple Clang 21, `-mcpu=native` | — | 0.21 Mq/s mean | reject vs portable |

The read sink is byte-identical. Release and ASan+UBSan test suites pass 6/6. Apple
`sample` keeps the hot stack in `hdr_value_at_percentile`, while disassembly confirms the
intended four-load/one-compare block structure. `-mcpu=native` maps M6 to Apple Clang's
`apple-m4` model and does not help. This ports the already-reviewed upstream #137 scalar
strategy onto the packed-feature revision pinned by this workspace.

**Decision**: **ACCEPT** the portable source change; **REJECT** `-mcpu=native`.
Detailed results: [`M6-EXP-001/README.md`](M6-EXP-001/README.md).

## M6 Stage 0 — 2026-09-29 — Decoder repair and measurement controls

Completed the missing V1/V2 offset reduction from upstream #137. The newly
offset-aware percentile path requires this bound for untrusted decoded offsets.
22 boundary cases cover zero, positive/negative offsets, wraps and INT32 limits;
the regression test fails against the old library. Release 6/6, ASan+UBSan 6/6,
logging-disabled 4/4, and 50,000 deterministic structured fuzz cases pass. Apple
libFuzzer is unavailable; this is randomized sanitizer coverage, not guided fuzzing.

The first M6 performance result is reclassified **PROVISIONAL**: rounded read
timings, one A/B pair, missing genuine-GCC validation, and incomplete profiling
do not establish the full acceptance gates. The initial native comparison also
changed -O2 to -O3. No new speedup is claimed for the decoder repair.
Follow the continuing loop in [`apple-m6/STATUS.md`](apple-m6/STATUS.md).

## M6-002 — 2026-09-29 — Remove immediate write prefetch

**REJECT default**. Candidate `09bff8f` removes the four prefetch calls in ordinary
and atomic paths, both offsets. Immutable referee write mean (last 80) falls from
712.68M to 706.45M ops/s (-0.87%), failing the targeted +2% gate. Read displays
0.22 Mq/s for both, sink identical. Supplemental six-pair experiments show strong
hot-write benefits (+13–25%), but a repeat low-precision read case regresses 20.25%
despite unchanged read source. Keep that observed binary-level regression visible.
Both builds pass 6/6 ctest and 2,700 oracle checks. Assembly confirms PRFM removal.
No GCC or hardware-counter acceptance claimed. Results and intervals:
[`apple-m6/M6-002/RESULT.md`](apple-m6/M6-002/RESULT.md).

## M6-003 — 2026-09-29 — Isolated O3, native and ThinLTO comparisons

**REJECT blanket flag change**. Six alternating pairs per comparison isolate O3
vs O2, native vs generic at O2, ThinLTO vs ordinary O2 linking, and native vs
generic at O3. O3/native do not deliver a robust 2% write gain. ThinLTO improves
ordinary hot writes by 38–47% but regresses low-precision read cases 11–13%.
All five builds pass 6/6 ctest and 2,700 oracle checks; paired checksums match.
This flag family stops after three default no-wins. Detailed intervals, raw data,
and reproducible scripts: [`apple-m6/M6-003/RESULT.md`](apple-m6/M6-003/RESULT.md).

## M6-004 — 2026-09-29 — Portable scan block widths

**IN PROGRESS**. Widths 8/16 stay scalar in Apple Clang and yield only ~1–2%
on long scans while hurting early crossings. Width 32 vectorizes and improves
dense long scans ~3.8x (p99 4571 -> 1197 ns), with ordinary writes near flat,
but tiny histograms regress 24–40%. Refine the scalar prefix before acceptance.
All widths pass ctest 6/6 and 2,700 oracle checks; sanitizer/referee/profiling gates
remain pending. [`apple-m6/M6-004/RESULT.md`](apple-m6/M6-004/RESULT.md).

### M6-004 prefix checkpoint — 2026-09-29

Candidate `20a40f0`: first 16 counters scanned in blocks of four. Six paired runs
retain ~4x long scans (dense p99 +294.69% [290.14%, 299.29%]) but tiny p50–p100
still regress 6–7%. ctest 6/6 and 2,700 oracle checks pass. Not accepted; next
test simplifies prefix-bound code generation. Raw results in `M6-004/prefix32/`.

### M6-004 masked-prefix finalist — 2026-09-29

Candidate `6930fd7` removes the observed tiny-read regression: dense p99 ~4x,
tiny reads +4–11%, all six-pair read intervals positive. ASan+UBSan ctest 6/6
and 19,260 boundary/offset/valid-removal checks pass. Write means near flat but
some intervals cross -1%. Still provisional pending referee/profile and broader
validation. Raw results in `M6-004/prefix-mask32/`.

### M6-004 extended checks — 2026-09-29

Immutable referee: 0.22 -> 0.90 Mq/s, identical checksum; write -0.076%.
Twenty new paired ordinary-write controls meet the -1% lower confidence gate.
However, extending early-crossing coverage exposes 16–47% regressions at indices
16–47. **Not accepted**; retain the long-scan gain as a useful candidate, not a
blanket recommendation. Matrix has a failed-sampler interference caveat and needs
rerun after cleanup. Profiling and genuine-GCC validation remain unavailable.

### M6 next-stage preparation — 2026-09-29

M6-006 candidate `1fe058d` preserves the iterator's empty-batch behavior and passes
ASan+UBSan ctest 6/6 plus 52,800 batch-oracle checks (all precisions, rotations,
lengths 1–32, duplicate targets). Batch performance remains unmeasured.
Atomic scaling harness validates final counts/buckets at 1/2/4/6/12 writers;
packed-width harness passes 48 independent percentile checks. These are prepared
diagnostics, not optimization wins. Keep timing serial and wait for sampler cleanup.

### M6-004 quartet crossing correctness — 2026-09-29

Candidate `df89e1f` adds four-counter reductions inside a crossing width-32 block.
Release and ASan+UBSan ctest pass 6/6 each; expanded oracle checks pass 34,680 in
both candidate builds and the sanitized baseline. Clang retains vectorization but
grows the extracted function from 253 to 461 instructions. **Unmeasured and not
accepted**; timing remains held while the diagnostic sampler is live. Validation,
hashes and assembly: [`apple-m6/M6-004/quartet32/VALIDATION.md`](apple-m6/M6-004/quartet32/VALIDATION.md).

### M6 batch contracts and measurement audit — 2026-09-29

Both baseline and batch candidate pass sanitizer-backed 52,800 batch, 37,275
equivalent-singular, and 9,030 edge checks. Added equivalent-work timing for
lengths 1/7/32, explicitly excluding the APIs' existing empty/p0 differences.
Its two execution orders pass correctness-only smoke checks; performance remains
unmeasured. Stricter pair-ID joining and completeness checks reproduce all 24
saved A/B summaries without rewriting evidence. Details:
[`apple-m6/M6-006/VALIDATION.md`](apple-m6/M6-006/VALIDATION.md).

### M6 population due diligence — 2026-09-29

Planning/correctness checkpoint, not a new timed experiment or acceptance.
Nine xhigh subagents generated six three-proposal reports and three independent
selection reviews. [Decision plan](apple-m6/population/PLAN.md) prioritizes
ordinary-write normalization/range-check experiments and closes further scan-width
breeding. [Chair probes](apple-m6/population/00-semantic-probes.md) expose
signed-state compatibility differences, coarse empty rounding, and a preexisting
above-2^53 batch/singular difference. Earlier test totals cover their recorded
domain only. Batch timing needs bounded calibration before its queued execution.
No library change, measured gain, baseline promotion or PR is made by this round;
accepted/rejected experiment counts are unchanged. Model, process-cleanup,
profiling, compiler and publication restrictions remain explicit in the plan.

### M6 W1/W2 implementation preparation — 2026-09-29

Independent write candidates `4565359` (outlined offset correction) and `32d332e`
(unsigned value bound) pass release and ASan/UBSan ctest 6/6 each, 2,700 query
checks, and 340 exact-write cases / 272,560 recording calls. Signed-state probe
outputs remain baseline-compatible. W1 trades normalization arithmetic for a hot
stack frame; W2 removes one branch/instruction. These are code-generation findings,
not timings or acceptance. Added prospective build manifests and fail-closed
measurement gates; 19 Python tests pass. Batch calibration and precise new write
controls remain unfinished, and sampler cleanup still blocks timing. No baseline
promotion or PR; no new timed acceptance/rejection count.
[Artifacts and reproduction](apple-m6/M6-WRITE-PREP/RESULT.md).

### M6 write controls and bounded-pilot preparation — 2026-09-29

No new timed experiment. Added 32 ordinary/atomic write controls and one precise
steady-sweep finalist companion, leaving immutable referees and candidate source
unchanged. All 33 pass untimed validation in baseline/W1/W2 release and sanitizer
builds; deliberate bin corruption fails. New common-work pilot controller and
frozen input/build protocols pass synthetic tests; total Python suite 29/29.
No real pilots, A/A, discovery or confirmation ran. Cleanup, the new case-level
executor, batch integration and portable acceptance remain open. Counts unchanged.
[Details](apple-m6/M6-WRITE-CONTROLS/RESULT.md).

### M6 case executor and sampler exit — 2026-09-29

Sampler session51776 now reports terminal exit143; helper cleanup is not yet
confirmed. Added a strict 32-case, six-pair A/A/discovery executor, preserving
locked work, input/build identity, raw failures and unresolved durations. All40
Python tests pass, including mocked complete workflows; **no real timing**.
Candidate source and baseline unchanged; no acceptance/rejection count change.
[Details](apple-m6/M6-WRITE-EXECUTOR/RESULT.md).

### M6 W1/W2 measured qualification — 2026-09-29

Fresh process inspection confirms no sampler/search/benchmark helper remains;
normal pushes of the C branches and parent checkpoints now succeed. Unchanged
baseline/W1/W2 each pass ctest 6/6 and 33 controls; Python suite passes 40/40.
Both frozen protocols calibrate 32/32 controls, then each completes 384 same-binary
A/A samples. Both fail the ±1% precision guard on 26/32 controls, with no checksum,
work or duration failure. **No discovery, confirmation or candidate speedup claim.**
Full raw evidence is preserved; the discovery gate rejects both datasets. A revised
measurement design/budget is needed before any rerun. Source acceptance/rejection
counts and baseline pointer remain unchanged.
[Results and all intervals](apple-m6/M6-WRITE-MEASURE/RESULT.md).

### M6 W1 bounded measurement retry — 2026-10-01

Predeclared longer 0.25–1.0 s kernels to test the failed short A/A precision
gate. The first calibration locked 28/32 controls; four rejection controls hit
the supplemental 268M-call cap before 0.25 s, so no A/A launched. A separate
fixed protocol raised only that harness cap to 1,073M calls, rebuilt baseline
`8c4cdcc` and W1 `4565359`, and passed CTest 6/6 plus 33 untimed controls on
both. Calibration locked 32/32; six-pair identical-binary A/A retained 384
samples but only 18/32 confidence intervals fit wholly within ±1%. One
duration was 0.248 s, below the frozen floor. Rejection-control intervals
remain particularly wide. **Measurement qualification failed; W1/W2 source
effects remain unknown.** No discovery, confirmation, baseline promotion or
acceptance-count change. [Plan, raw evidence and result](apple-m6/M6-WRITE-MEASURE/RETRY-RESULT.md).

### M6 W2 refreshed on current upstream C — 2026-10-01

Upstream main `05e06cc` includes #158's counted-recording refactor and
nonnegative-count contract, so the old W2 branch was not an appropriate new
baseline. Reapplied only the two unsigned value-bound predicates as fork
experiment `8d0c00d`. Release and sanitizer CTest 9/9 and 340-case physical
write oracle pass; Apple Clang O2 emits one fewer instruction in each of four
recording entry points. Unprivileged per-CPU busy ticks do not establish exact
core residency. A frozen 96-process initiated-versus-interactive QoS screen
fails its ≤1.05 within-class max/min stability rule on the rejection cases.
No candidate benchmark/profile, acceptance, upstream PR or submodule promotion.
[Source patch, full data and decision](apple-m6/M6-W2-CURRENT/RESULT.md).

## C PR review round — 2026-09-29

[Review record](PR-REVIEW-2026-09-29/README.md): re-audit all 11 open C PRs by
`fcostaoliveira`/`filipecosta90`, their exact heads, Paulo's comments, main's
sanitizer/batch failures, and combined merge behavior. Historical mappings:
#138 → EXP-002; #139 → EXP-003/004/005; #140 → EXP-006; #141 → EXP-007;
#150 → EXP-PACKED-READ and packed-memory review rounds; #144/#149/#154–157 →
the September CI/hardening and upstream campaign sections above.

Original-head validation: 36 arm64 build configurations, 170 passing CTest
executions; additional probes confirm blockers despite green CI. Exact CI
crashes and regression probes are retained. Fixes, final reviewed hashes and
per-PR comments are recorded in the round directory as work completes.
This is a review/hardening round, not a performance acceptance; counts unchanged.

### Post-merge stable/master/future comparison — 2026-09-30

[Active round](OPT-ROUND-2026-09-30/STATUS.md): compare upstream release 0.11.10,
pre-batch master, latest master including #140/#141, and open #158 as a future
correctness/performance reference. Immutable referee drivers are unchanged
across the first three revisions. No new accepted/rejected decision yet;
workspace counts and accepted submodule pointer remain unchanged.

First Apple-silicon arm64 qualification: all four release CTest suites pass
5/5. Six interleaved immutable-referee invocations have identical read
checksums; write medians are flat within measured same-binary drift, while
stable single-read shows a rounded 0.19–0.20 M/s versus 0.22 M/s on master.
Batch-only #140/#141 do not change the singular path on arm64. Full batch
oracle coverage passes on pre-batch and latest master; release 0.11.10 has
historical rotated/signed-state semantic mismatches, so timings use the
validated common nonrotated positive-percentile domain. Raw files and limits
are in the round status. No new optimization acceptance decision.

The unchanged project four-percentile-list benchmark, run twice per revision
with five timed repetitions each on Apple arm64, measured 20.85–20.89 µs/list
on stable and 1.220–1.221 µs/list on latest master (~17.1× throughput).
A supplemental batch probe validated equal outputs at all four source points
and showed the same large dense-list gain for both 7 and 32 percentiles.
Apple read/write sampling confirmed the expected hot functions but did not
resolve inner-loop bottlenecks. At initial publication, the
[three C-only charts](C-PERFORMANCE-BY-ARCH.md) had Intel/AMD/Graviton cells
marked TBD; fleet measurements arrived later. No new source candidate was
accepted by this Apple-only round.

2026-10-01 cross-runner interpretation audit: [the architecture page](C-PERFORMANCE-BY-ARCH.md)
now distinguishes PR #158 fleet revisions from the older Apple `main` point.
The large Apple write/list lead was already present in 0.11.10, so it is not
caused by the merged optimizations. A supplemental [RNG probe](C-PERFORMANCE-CHARTS/rng_probe.cpp)
found that Apple libc++ and GNU libstdc++ choose different
`default_random_engine` types; on Apple, substituting `minstd_rand0` for
`minstd_rand` changed the batch-list median by less than 1%. The exact
cross-architecture cause remains unestablished. The Apple chart uses
`e4e8b0a`, while the fleet list chart uses #158; #158's scalar batch scan
changes arm64 performance, so Apple is not a #158 proxy. Acceptance counts
unchanged.

2026-10-01 [M6 root-cause diagnostic](C-PERF-ROOTCAUSE-2026-10-01/RESULT.md):
unchanged C `e4e8b0a` library, separately linked probe. Background QoS
slowed the M6 write path ~6.1× and four-percentile list ~7.1× versus
interactive, while default/utility matched interactive. C `-O2` vs `-O3`
and generic `apple-m1` vs native `apple-m4` target changed results by only
single-digit percentages. The list scan to p99.9 is 84,520 bytes, which may
fit M6 Super L1D but exceeds documented server-core L1D sizes. No physical
core-residency or cache-miss counter evidence, so the cross-CPU cause remains
unproven. Counts and accepted submodule pointer unchanged.

### C PR review closeout — 2026-09-29

All 11 PRs reviewed and commented at exact commits; eight branches received
non-forced corrective pushes. Five verdicts are MERGE-READY; six are NEEDS WORK.
Native performance/profile gates remain pending by explicit user direction.
The combined state passes local release/sanitizer/no-zlib tests and historical
crash replay. Dense issue #118 remains a release-level blocker. The
[review ledger](PR-REVIEW-2026-09-29/README.md) has final hashes, comments, findings
and CI/fuzz evidence. No optimization acceptance count or baseline pointer changed.

### Issue #118 and macOS CI follow-up — 2026-09-30

[Live status and evidence](ISSUE-118-2026-09-30/STATUS.md): a current-main
branch detects decoded counter-total overflow, preserves the public reset ABI,
and rejects overflowing V0/V1/V2 streams before publishing a histogram.
Exact-head release, sanitizer, no-logging and fork CI pass; the native Linux
ASan and UBSan coverage-guided batch also passes on the head refreshed with
current main. Upstream [#159](https://github.com/HdrHistogram/HdrHistogram_c/pull/159)
is open with a commit-specific MERGE-READY verdict for the reset/import scope.
The same audit finds the existing
macOS CI runs only two logging-enabled Apple-silicon jobs despite `x64` matrix
labels, with no explicit Intel or macOS sanitizer/no-logging coverage.
This is hardening/CI analysis, not a measured optimization; counts unchanged.

### Explicit macOS CI coverage — 2026-09-30

[CI-only PR #160](https://github.com/HdrHistogram/HdrHistogram_c/pull/160)
pins macOS Intel and Apple-silicon runners, asserts the actual architecture,
tests logging-enabled/disabled Debug and RelWithDebInfo on both, and adds
ASan+UBSan jobs on both. All 25 fork CI jobs passed; refreshed-head upstream
checks passed and a commit-specific MERGE-READY comment was posted. This is a validation
coverage change, so no benchmark or optimization acceptance count applies.

### Redis/Valkey embedded-core hardening and size audit — 2026-10-01

[Report and reproducible artifacts](C-HARDENING-2026-10-01/README.md) preserve
the two upstream PR plans and scoped Supabase assessment, and investigate
actual Redis/Valkey server and benchmark binaries. Vendor updates retain the
local iterator extension and each project's allocator adapter; Valkey uses
different allocation callback names from Redis in these snapshots.

An initial matrix inherited an unpinned recording-path refactor from temporary
consumer snapshots. Its measurements are retained as superseded evidence;
the authoritative matrix is rebuilt from PR #158's pinned source. The reusable
importer initially missed the public-header include in hdr_tests.h; compilation
caught it and flattening was corrected. An initial isolated CMake source-property
setting did not reach the library's directory scope; emitted compile flags
were inspected, corrected with target options, and CTest rerun before timing.
The first Valkey allocator probe used Redis names and failed to link; selecting
the actual Valkey names corrected the probe without changing its adapter.

This is build/compatibility research with draft consumer patches, not a new
accepted core optimization. Existing acceptance counts and submodule baseline
remain unchanged. Final measurements and validation limits are in the report.

The final 18-variant pinned matrix passes all smoke/contract probes. Normal
Makefile builds reproduce the selected matrix sizes exactly: hidden HDR plus
section GC retains SIMD and saves 12 KiB per stripped server and 8 KiB per
stripped benchmark relative to the adapted candidate's ordinary build. Redis
passes 125 targeted tests; Valkey passes 61 including module loading (after
building its initially missing test-module fixture). Six GCC/Clang core builds
pass CTest 5/5. Supplemental profiling confirms the SIMD scan bottleneck;
scalar queries are 1.5–1.9x slower in the bounded probe. Hidden+GC performance
neutrality is not qualified: baseline drift exceeds the 1% acceptance gate.
Draft patch pairs and raw size/timing/profile evidence are committed locally;
no upstream PR or accepted submodule pointer change is made by this audit.

The [Os/O3 follow-up](C-HARDENING-2026-10-01/os-vs-o3/README.md) compares
four alternating pairs per compiler with fixed O3 callers and separately
compiled Os/O3 libraries. All four builds pass CTest 5/5 and probe checksums
match. GCC's two-digit paired median throughput ratios favor O3 (1.25x record,
1.40x query), but pair ranges are wide; Clang's two-digit ranges straddle
parity, and three-digit queries show no clear gain with either compiler.
The previous Os recommendation is qualified as size-first, not a runtime
optimum. Assembly confirms GCC O3 specializes the single-record wrapper;
supplemental cycle profiles are saved. Full static-only `all` initially failed
on example include propagation; explicit CTest targets built successfully.
No acceptance decision or count changed.

### Native Intel/AMD/ARM Os/O3 validation — 2026-10-01

The user requested actual fleet validation of the compiler tradeoff. The
[native audit](C-HARDENING-2026-10-01/fleet/STATUS.md) pins the newer PR #158
tip `d21d0843b492023077553b3eba26b3efa16c15f5`, keeping the earlier `bcb5c1f`
as a supplemental reference. Three idle native runners use GCC 13.3/Clang 18.1,
core pinning, alternating flag order, immutable full benchmark drivers and
competing-work monitoring. All 24 core configurations pass CTest 5/5 before
timing. Consumer builds measure Os/O3 with and without HDR-private visibility
and section GC; full measurements/profiles are running. Connection details
stay outside the repository. No new optimization/default accepted; counts
and the pre-existing submodule pointer remain unchanged.

The native audit is now complete: [results](C-HARDENING-2026-10-01/fleet/RESULTS.md),
[runner inventories](C-HARDENING-2026-10-01/fleet/RUNNERS.md), and
[pinning methodology](C-HARDENING-2026-10-01/fleet/RUNNER-METHODOLOGY.md).
All 120 CTest executions, 24 consumer variants and 24 allocator/iterator
contract probes pass. GCC O3/Os recording/read ratios are Intel 1.975/1.071,
AMD 1.966/1.363, ARM 1.439/3.469. Clang ratios are Intel 1.009/0.919,
AMD 1.277/1.235, ARM 0.997/0.443. Preserve precision-dependent results and
repeat variation; this is not an end-to-end server throughput result.

Actual-archive probes exposed an Intel private-O3 recording slowdown; a full
immutable-driver countercheck instead showed 1.060x recording and 0.999x read
throughput versus ordinary O3. The recording bytes match but placement differs.
Keep both observations; no blanket performance-neutrality claim is accepted.
ARM Clang O3 read assembly carries the running total through four scalar
prefix additions; Os forms a vector block sum first. This is a concrete
compiler-codegen lead, not an implemented optimization.

The post-check initially mistook the checkout path `current-Os` for a caller
optimization flag. Inspecting only emitted C_FLAGS corrected that harness
assertion; actual callers remained O3 throughout. The inventory collector
initially requested obsolete `libhd21` and an x86-only dependency on ARM;
resolving distribution/architecture-specific dependencies fixed collection.
Multiple hwinfo selectors produced only the last category, so separate CPU,
memory and system captures were saved. Tools were extracted privately without
host package installation. Full raw identifying output stays outside git;
sanitized hardware, OS, compiler, topology and settings snapshots are retained.
No new optimization/default accepted, no PR/push, and acceptance counts and
the pre-existing submodule pointer are unchanged.

### ARM Clang O3 percentile cause and candidate — 2026-10-01

[Full evidence and review package](C-ARM-CLANG-SCAN-2026-10-01/RESULTS.md).
The broad shared-tail refactor restores ARM SIMD but is rejected: repeated AMD
Clang O3 full reads fall to 0.8527x despite identical AVX2 bytes, moved 16 bytes.
A narrow Clang AArch64-only crossing-loop unroll-disable pragma gives 2.1198x
full O3 read throughput, with recording effectively unchanged (1.0036x) and
Os flat. Every tested GCC/x86 executable text section matches baseline exactly.
Scalar-only controls retain ~1.315x gain after shortening the recurrence; native
profiles support greater instruction parallelism. Boundary, sanitizer and ARM
record/decoder fuzz tests pass. Early crossings lose up to ~11% throughput,
about 0.6–0.7 ns/query; no always-faster claim is made.

Failed test drafts and vectorizer-disable flag ordering attempts are recorded;
the latter were caught by disassembly and corrected before using their timing.
The final patch applies and passes local correctness on current upstream, but
timing qualification remains at the requested PR #158 pin. Required Opus review
could not run because of the weekly account limit. No MERGE-READY, source
acceptance, upstream PR or push; optimization counts and submodule state unchanged.


The user subsequently explicitly requested opening the candidate despite the
previously disclosed pending gates. Draft [PR #167](https://github.com/HdrHistogram/HdrHistogram_c/pull/167)
is open: `dfd5121` on upstream `57db422`, four guarded source lines plus the
44-line boundary test. The PR body distinguishes #158-pin performance from
current-main correctness, discloses early-crossing losses, and keeps independent
review/final-head qualification pending. CI, fuzzing and automated review began.
No merge, MERGE-READY claim, accepted submodule update or count change.

The [Apple Clang follow-up](C-ARM-CLANG-SCAN-2026-10-01/apple/RESULTS-APPLE.md)
measured the original PR #167 head on Apple M6 / Apple Clang 21 against its
merge base in same-session ABBA runs. Its full read driver improved 2.612× and
writes changed −0.185%, with matching checksums; position-3 early crossings
lost about 19.3% throughput, beyond the experiment's ~11% limit. A second
crossing ABBA confirmed the result. The PR's pragma guard was narrowed to
exclude Apple (`858751b`), and final Apple assembly equals base. All 9 CTests
pass. A native Linux AArch64 Clang 18 CI job now compiles the guarded line and
passes on PR head `a7bcc7b`. This is a portability qualification of the
existing candidate, not a new accepted optimization; counts and submodule
baseline remain unchanged.

### Latest merged-master Apple M6 baseline — 2026-10-02

[Full report, raw logs and reproducible parser](C-M6-MASTER-2026-10-02/RESULT.md).
The unchanged C benchmark drivers compare release `0.11.10` (`18c7a324`)
with upstream master `102aefb3` in same-session ABBA runs, Apple Clang 21.
At `-O2`, writes change −0.23%, single-percentile read throughput rises
11.33%, and a four-percentile list rises 31.72×. At `-O3`, the corresponding
changes are −0.17%, +12.86% and 31.70×; at `-Os`, +0.13%, 2.86× and 30.34×.
The `-Os` single-read result is about 2.55× the same source at `-O3`; built
assembly shows a vector block sum under `-Os` versus a scalar prefix chain
under `-O3`. Matching read sinks, 5/5 stable CTests, 9/9 master CTests in
all modes, and a separate four-shape fingerprinted batch probe support the
comparison. Explicit user-interactive QoS was verified, but physical-core
residency was not observed. New head `c4ef7490` changes the 32-bit Windows
atomic path; its Apple write/read code matches the timed head byte for byte,
and the `-O2` list timing was counterchecked. This is a baseline measurement,
not a new optimization or acceptance; counts and the submodule pointer stay
unchanged.

### Apple `-Os` versus `-O3` scan cause — 2026-10-02

[Controlled current-master investigation](C-M6-OS-CAUSE-2026-10-02/RESULT.md).
Apple Clang 21's `-O3` unrolling lets the four-count block sum reuse four
dependent crossing-prefix additions; `-Os` instead emits an independent SIMD
reduction and one running-total add. The immutable read workload crosses
after 5,084–5,340 four-count blocks per query. Enabling the existing
unroll-disable hint for Apple in an isolated worktree makes `-O3` read
103.696 → 39.548 seconds (2.622×), same sink, while CTest passes 9/9.
The `-Os` object text is identical with/without the hint. A matching-checksum
short-crossing probe finds index-3 throughput about 19% worse with the hint;
the earlier Apple exclusion remains correct. Diagnostic only: no source
acceptance, build-default change, count change, or submodule-pointer update.

### Upstream main batch-fuzzer failure closeout — 2026-10-05

[Audit and source-linked evidence](CI-FUZZ-2026-10-05/STATUS.md). The last
failing batch run, 2026-09-28 at `1343a189`, found real UBSan signed overflow
in malformed log `StartTime` conversion. The saved crash input reproduces
under sanitizers on that revision; current `8885476f` rejects it with
`-ERANGE`. #154 fixed the conversion, following #153's separate timestamp
parser overflow fix. The 2026-09-30 and 2026-10-05 batch runs pass both
sanitizers. Diagnostic only; no source change, acceptance-count change, or
submodule-pointer update.

### Go packed master deep-fuzz campaign — 2026-10-07

[Status, source pins and remote runs](GO-FUZZ-2026-10-07/STATUS.md). Upstream Go
`master` now includes PackedHistogram #75, fuzz infrastructure #76/#78/#79,
hardening #80/#103, and packed follow-ups #81–#83 at `5ffadfa`. The fork's
`master` was fast-forwarded to that commit, and two remote workflows were
dispatched: native Go fuzzing of all ten targets for up to 300 minutes each,
and a one-hour shared ClusterFuzzLite AddressSanitizer batch. Both outcomes
remain pending. Go submodule pointer advanced; no C source change, benchmark,
or C optimization acceptance-count change.
Additional workflow-only fork branches dispatch the same ten targets for
300 minutes on Linux ARM64 and 120 minutes on macOS ARM64. These runs also
remain pending and do not change any acceptance count.

**19:56 UTC update:** The original `5ffadfa` x86_64 native run passed all ten
targets, as did its ASan batch. The Linux ARM64 `FuzzPackedDifferential` job
failed after 3h31m/55.1 million executions with an unexpected fuzz-worker
exit status 2; a 174-byte failing input was saved, but no library assertion or
panic was logged. Dedicated ARM replay passed explicit corpus replay and a
one-minute fuzz run; two five-hour targeted reruns are queued. The macOS jobs are still
running. Upstream #105 merged as `de66007`; the fork and workspace Go submodule
advanced to it, and new native/ASan deep campaigns were dispatched. None of
the first four campaigns covers #105. No C acceptance-count change.

### Go fleet deep fuzz, 2026-10-07/08 (no C acceptance-count change)
Ran all 10 native Go fuzz targets for 6 h each on three OSS-fleet VMs (Intel Sapphire Rapids, AMD Zen 5, AWS Graviton
Neoverse V2) at upstream `de66007` (includes #105), using `scripts/fleet-go-fuzz.sh`. Result: 30/30 targets PASS, no crash,
no new failing input. Executions: Intel about 5.4 B, AMD about 9.6 B, Graviton about 36 M (arm64 about 150x slower per second,
cause not found). `FuzzPackedDifferential`: 172 M (Intel), 271 M (AMD), 0.76 M (Graviton). The earlier GitHub ARM64 failure
(55 M executions, exit status 2, input does not reproduce at `5ffadfa` or `de66007`) is **not** explained or cleared by the
ARM VM run, which did not reach that depth. Details: `experiments/GO-FUZZ-2026-10-07/FLEET-DEEP-FUZZ-RESULT.md`.

### CPU MCP codegen and packed-search audit — 2026-10-17

[Full report, compiler output and untimed fixture audit](CPU-MCP-2026-10-17/README.md).
Unchanged C 0.12.1 at `30e9ce6`; Apple Clang ARM64/x86-64 and GCC ARM64 at
O2/O3/Os plus compiler-only unrolling controls, 24 successful compilation outputs.
Packed narrow-count SIMD is lost under some O3 unrolling decisions and restored
when unrolling/complete peeling is disabled. No speed claim or proposed global flag.
Clang ARM64 already selects packed-search bounds with conditional selects, while
Clang x86-64/GCC ARM64 O3 retain branches. Reconstructed old fixture populations
223/410/594 use only 892/1640/2376 active index bytes: its random input does not
establish cache-cold search loads. This qualifies the historical mechanism claims;
the rejected search patches remain rejected. Fixture O2 and ASan/UBSan output match.
Native Linux codegen/cache counters need a user-specified fleet host. No benchmarks,
library changes, PRs, accepted-baseline or experiment-count changes.

### User-authorised Mac packed-scan pilot — 2026-10-17

[Result and raw measurements](CPU-MCP-2026-10-17/mac/RESULT.md). Apple M1,
Apple Clang 17 O3, one scoped crossing-loop unroll-disable pragma. Baseline
same-binary A/A screen then three fixed ABBA rounds across 92 cases; native
frequency/core residency unobserved, no portable qualification. SIMD restored
for narrow packed sums; early crossings and four-byte paths regress. Shared
function register-save changes also affect source-unchanged width-8 cases.
Candidate rejected for advancement, not an accepted optimisation. Baseline and
candidate CTest 9/9; exhaustive fixture oracle and candidate ASan/UBSan pass.
This is a diagnostic pilot outside the numbered acceptance ledger; existing
acceptance counts and submodule pointer remain unchanged. The user's Mac timing
permission was scoped to this follow-up and does not replace the fleet rule.

## Corrections and status notes — 2026-12-03

The log is append-only, so corrections to entries above are recorded here.

- **None of EXP-001 to EXP-007 is an example of the optimization loop** now defined in
  [AGENTS.md](../AGENTS.md#the-optimization-loop). They were single-agent experiments with no
  population records; EXP-002 and EXP-006 were judged on one A/B run and EXP-007 on two rounds;
  only EXP-002 and EXP-003 have a profile; none has a cpu-perf consultation record or a TMA tree
  (both rules are later). Review verdicts are recorded as one line; reviewer output was not retained.
- **EXP-001** has no folder: the raw benchmark output was not retained. Its numbers are those of
  the entry above.
- **EXP-002**: the entry reports gcc write −6.2% as noise from a single run. Under the current
  rule that would not pass without an A/A noise floor; none was measured.
- **EXP-007**: 86,789 → 203,380 calls/s is +134.3%, not +134.4%. The raw file says "ctest 4/4", other
  entries 5/5, and the pinned commit runs six; the count on that branch was not re-checked.
- **"Pointer bumped" and "submodule tip = best accepted state"** statements above are no longer
  true. The parent repository pins `HdrHistogram_c` at `8c4cdcc`, which contains none of EXP-002,
  003/004, 006 or 007. They were merged upstream as #138, #139, #140 and #141 (2026-09-29 and
  2026-09-30) and are off-limits for new experiments.
- **Pull-request states** above are those of the day each entry was written. On 2026-12-03 every
  HdrHistogram_c pull request named in this log is merged, except #133 (closed).
- **Machine names**: `clx1` and `gnr1` in entries and file names above are neutral aliases for a
  Cascade Lake and a Granite Rapids x86-64 server.
- The three-proposer "chair" pipeline, its scripts and the token ledger were removed on this date;
  they never produced a committed record. Entries above have no token-cost data.

## POP-001 — 2026-12-03 — Unsigned recording range check — REJECT

Proposal 2 won with rank sum 2 (proposals 1 and 3 scored 3 and 4). GCC CTest passed 6/6. Interleaved write throughput fell 2.1821% (313,343,170 to 306,505,822 ops/s, 12.8318% noise floor), missing the timing gate. Read throughput rose 2.7640% (180.9 to 185.9 K queries/s, 2.7840% floor). The candidate emitted one fewer conditional range-check branch. Sampling and TMA were unavailable. [Population record](POP-001/population/) · [round record](POP-001/README.md)
