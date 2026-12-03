# hdr-agent-workspace

Performance-optimization workspace for [HdrHistogram_c](https://github.com/HdrHistogram/HdrHistogram_c) —
the C implementation of HdrHistogram (high-dynamic-range histograms).

It holds the benchmark harness, the rules and the record for measured optimisation of the
`hdr_record_value` write path and the `hdr_value_at_percentile` read path, and the maintainers'
record of hardening, upstream pull requests and releases for the C, Go and Rust ports.

**Rules for agents and people: [AGENTS.md](AGENTS.md).** It defines the optimization loop
(idea, coordinator, population, vote, benchmark, second verification, record) and the accept
rule, and nothing else restates them. Not a maintainer? Start with
[docs/PARTICIPANTS.md](docs/PARTICIPANTS.md): you benchmark on your own machine.

> **Public repo:** no secrets, credentials, tokens, private IPs, e-mail addresses, customer names,
> Slack, or ticket references anywhere in this tree.

> **What a fresh clone builds.** The `HdrHistogram_c` submodule is pinned to `8c4cdcc`, which is
> behind upstream and does not contain the read-path experiments described below (EXP-002 to
> EXP-007, merged upstream as #138 to #141). Those are off-limits for new experiments; the list is
> in [AGENTS.md](AGENTS.md#the-pinned-baseline-and-what-is-off-limits).

The sections below are dated status reports. Each says when it was written; pull-request states
were last checked against GitHub on 3 December 2026.

---

**C review round, 2026-09-29:** [all 11 open PRs reviewed](experiments/PR-REVIEW-2026-09-29/README.md),
with commit-specific comments and fixes pushed to eight branches. Five are
MERGE-READY; six need work. Native performance/profile qualification remains
explicitly pending. Experiment counts and the accepted baseline are unchanged.

**C consumer hardening, 2026-10-01:** [Redis/Valkey integration and size report](experiments/C-HARDENING-2026-10-01/README.md)
contains pinned vendor-update drafts, final-binary size experiments, the two
upstream hardening/build plans, and Supabase's indirect Node exposure.
This investigation does not change optimization acceptance counts.

**Go status, 2026-10-08:** **[hdrhistogram-go v1.4.0](https://github.com/HdrHistogram/hdrhistogram-go/releases/tag/v1.4.0) is released**
at upstream `master` `687f303`. It ships the sparse [`PackedHistogram`](https://github.com/HdrHistogram/hdrhistogram-go/pull/75)
(~0.3 KB instead of 184 KB per lightly populated histogram), the map multi-percentile query 4.2x to 5.7x faster than v1.3.0
([#115](https://github.com/HdrHistogram/hdrhistogram-go/pull/115), [#116](https://github.com/HdrHistogram/hdrhistogram-go/pull/116)),
and fixes for hostile decoding, total-count overflow, negative values and huge-count percentiles. Session record and open
follow-ups: [GO-MAINTAINER-2026-10-07](experiments/GO-MAINTAINER-2026-10-07/STATUS.md); release notes:
[RELEASE-GO-1.4.0](experiments/RELEASE-GO-1.4.0/README.md); speed-ups: [GO-PERC-OPT-2026-10-08](experiments/GO-PERC-OPT-2026-10-08/LEDGER.md).
Fuzzing: x86_64, ASan and a 6-hour fleet run of all 10 targets at `de66007` passed ([campaign](experiments/GO-FUZZ-2026-10-07/STATUS.md));
two `FuzzPackedDifferential` worker exits on GitHub's ARM64 runners (~55-56 M executions) remain unexplained. A post-release deep
fuzz of `687f303` (native 60 min x 10 targets, and the ClusterFuzzLite ASan batch) passed.

## C performance by architecture

Previous stable C release `0.11.10` versus a newer C revision on each runner.
Apple measured upstream `main` at `102aefb` (`-O2`; newer `c4ef749` Apple
code checked); Intel, AMD, and Graviton measured
PR #158 (fixed tip for writes, earlier tip for reads/lists). These are
within-runner before/after results, **not** a same-revision CPU ranking.

![C write benchmark: previous stable versus newer C by runner](experiments/C-PERFORMANCE-CHARTS/write.svg)

![C single-percentile benchmark: previous stable versus newer C by runner](experiments/C-PERFORMANCE-CHARTS/read.svg)

![C four-percentile list benchmark: previous stable versus newer C by runner](experiments/C-PERFORMANCE-CHARTS/list.svg)

[Measurements, raw logs, and method](experiments/C-PERFORMANCE-BY-ARCH.md).
[Apple M6 latest-master `-O2`/`-O3`/`-Os` comparison](experiments/C-M6-MASTER-2026-10-02/RESULT.md)
includes ABBA results, source pins, checksums, and the QoS/core-placement limit.
[Why Apple Clang `-Os` wins the long single-percentile read](experiments/C-M6-OS-CAUSE-2026-10-02/RESULT.md)
isolates a four-add scalar dependency under `-O3`; a one-line unroll-control
restores SIMD and 2.62× read throughput, but slows early crossings about 19%.
[Why Apple M6 leads on some C workloads](experiments/C-PERF-ROOTCAUSE-2026-10-01/RESULT.md)
records compiler, QoS, cache-size, and working-set controls.

---

## Cross-language comparison — C / Go / Rust / Java

The **same** log-normal workload run through each HdrHistogram port on one core of an
**Granite Rapids x86-64 server**, host-optimized build, kbest. Higher is better.
Full methodology + runnable harnesses: [`experiments/CROSS-LANG/`](experiments/CROSS-LANG/RESULTS.md).

![C / Go / Rust / Java on Granite Rapids](experiments/CROSS-LANG/cross-lang-granite-rapids.png)

| Operation | C | Go | Rust | Java |
|-----------|----:|----:|----:|----:|
| **write** · varied (real ingestion) | 415 M/s | 303 M/s | 380 M/s | **435 M/s** |
| **read** · single percentile | **767 K/s** | 764 K/s | 504 K/s | 508 K/s |

**Reads** split two ways: C's AVX2 scan and Go v1.3.0's blocked skip-scan lead (~1,300 ns);
Rust's generic `Counter` widening and Java's iterator-based percentile trail (~1,980 ns).
**Writes** land within ~1.4× (Java ≈ C > Rust > Go on real, varied ingestion). The naive
*constant*-value write (C/Java collapse to 1.93 ns) is a JIT/compiler hoisting artifact, not
real ingestion — see [RESULTS.md](experiments/CROSS-LANG/RESULTS.md). Batch APIs are omitted:
Java has none, so a fair single-call comparison isn't possible.

---

## Upstream PRs — cross-port status (C and Rust checked 2026-12-03; Go as of 2026-10-08)

Changes proposed to the three ports from this workspace.

### C — [HdrHistogram/HdrHistogram_c](https://github.com/HdrHistogram/HdrHistogram_c) (fork `fcostaoliveira/HdrHistogram_c`)

Every pull request listed here is merged except #133. Upstream has released 0.12.0 (2026-10-02)
and 0.12.1 (2026-10-16). None of #137 and later is in the commit this workspace pins.

| PR | State | What |
|----|-------|------|
| [#134](https://github.com/HdrHistogram/HdrHistogram_c/pull/134) | merged 2026-06-28 | AVX2 vectorized prefix-sum in the percentile scan (read) |
| [#135](https://github.com/HdrHistogram/HdrHistogram_c/pull/135) | merged 2026-06-28 | bypass `normalize_index` on the record hot path when offset==0 (write) |
| [#136](https://github.com/HdrHistogram/HdrHistogram_c/pull/136) | merged 2026-06-28 | single unsigned bounds check on the record path (write) |
| [#133](https://github.com/HdrHistogram/HdrHistogram_c/pull/133) | closed; the maintainer applied his own variant | guarded stores in `update_min_max` |
| [#137](https://github.com/HdrHistogram/HdrHistogram_c/pull/137) | merged 2026-09-18 | portable block-summed scalar scan and offset-safe dispatch |
| [#138](https://github.com/HdrHistogram/HdrHistogram_c/pull/138) | merged 2026-09-29 | widen the AVX2 percentile scan 4→16 per iteration (EXP-002) |
| [#139](https://github.com/HdrHistogram/HdrHistogram_c/pull/139) | merged 2026-09-30 | prefetch `counts[]` ahead of the scan (EXP-003/004) |
| [#140](https://github.com/HdrHistogram/HdrHistogram_c/pull/140) | merged 2026-09-30 | single-pass `hdr_value_at_percentiles` (EXP-006) |
| [#141](https://github.com/HdrHistogram/HdrHistogram_c/pull/141) | merged 2026-09-30 | blocked skip-scan for the batch path (EXP-007) |
| [#158](https://github.com/HdrHistogram/HdrHistogram_c/pull/158), [#167](https://github.com/HdrHistogram/HdrHistogram_c/pull/167) | merged 2026-10-01, 2026-10-02 | non-negative counts in the AVX2 scan; no crossing-loop unrolling on non-Apple AArch64 Clang |
| [#145](https://github.com/HdrHistogram/HdrHistogram_c/pull/145)–[#149](https://github.com/HdrHistogram/HdrHistogram_c/pull/149), #153–#157, #159, #162, #168 | merged 2026-09-14 to 2026-10-02 | hardening found by the packed review and by fuzzing |
| [#150](https://github.com/HdrHistogram/HdrHistogram_c/pull/150) | merged 2026-10-01 | sparse variant (see [Sparse / packed histogram](#sparse--packed-histogram--the-memory-feature-2026-08)) |
| #175–#178, #183, #184 | merged 2026-10-16 | empty-histogram and percentile edge fixes (0.12.1) |

### Go — [HdrHistogram/hdrhistogram-go](https://github.com/HdrHistogram/hdrhistogram-go) (fork `fcostaoliveira/hdrhistogram-go`)
| PR | State | What |
|----|-------|------|
| [#57](https://github.com/HdrHistogram/hdrhistogram-go/pull/57) | ✅ **MERGED** `22a1b78` | flat `counts[]` scan in `ValueAtPercentile` — read +133% |
| [#58](https://github.com/HdrHistogram/hdrhistogram-go/pull/58) | ✅ **MERGED** `bbda977` | flat `counts[]` scan in `ValueAtPercentiles` (batch) — +303% |
| [#59](https://github.com/HdrHistogram/hdrhistogram-go/pull/59) | ✅ **MERGED** `37ca617` | single unsigned bounds check in `RecordValues` (write) — +7% |
| [#62](https://github.com/HdrHistogram/hdrhistogram-go/pull/62) | ✅ **MERGED** `ebe2303` | `range` over `counts[]` in the scans to elide bounds checks — read **+72%** |
| [#63](https://github.com/HdrHistogram/hdrhistogram-go/pull/63) | ✅ **MERGED** `6b5dd0d` | `ValueAtPercentilesSlice` — ordered `[]int64` batch (no map alloc) — batch **+42.5%** |
| [#64](https://github.com/HdrHistogram/hdrhistogram-go/pull/64) | ✅ **MERGED** `b00adb1` | blocked prefix-sum skip-scan (read **+50%**) + write bounds-check elision (**+5.1%**) + `Import` length hardening |
| [#65](https://github.com/HdrHistogram/hdrhistogram-go/pull/65) | ✅ **MERGED** | fix 6 untrusted-input panics in `Decode`/log-reader + native Go fuzzers + ClusterFuzzLite/CI (repo had zero fuzzing) |
| [#66](https://github.com/HdrHistogram/hdrhistogram-go/pull/66) | ✅ **MERGED** | `Mean` int64 overflow · `normalizingIndexOffset` C/Java wire bug · `BaseTime` log-casing · `StartTime` UTC (closes #61) |
| [#67](https://github.com/HdrHistogram/hdrhistogram-go/pull/67) | ✅ **MERGED** | percentile edge contracts — empty histogram (closes #60), negative clamp, map phantom key |
| [#68](https://github.com/HdrHistogram/hdrhistogram-go/pull/68) | ✅ **MERGED** | percentile `max(count,1)` — 0th percentile == recorded min across all 3 APIs; addressed @dkropachev negative-clamp review + added cross-API test |
| [#69](https://github.com/HdrHistogram/hdrhistogram-go/pull/69) | ✅ **MERGED** | `Reset` clears tag/start/end time, not just counts |
| [#70](https://github.com/HdrHistogram/hdrhistogram-go/pull/70) | ✅ **MERGED** | bench: remove dead fill loop that panics for b.N>1e6 |
| [#71](https://github.com/HdrHistogram/hdrhistogram-go/pull/71) | ✅ **MERGED** | test-only coverage boost 85.9%→87.8% (zigzag ladder, overflow guard, merge/corrected edges) |
| [#72](https://github.com/HdrHistogram/hdrhistogram-go/pull/72) | ✅ **MERGED** | log reader: decode final interval line lacking a trailing newline (was silently dropped) |
| [#73](https://github.com/HdrHistogram/hdrhistogram-go/pull/73) | ✅ **MERGED** | test-only: pin golden values for the logV2 reader fixtures (was err==nil/NotNil only) |
| [#74](https://github.com/HdrHistogram/hdrhistogram-go/pull/74) | ✅ **MERGED** | `RecordValues` rejects a negative count (was silently driving counts/TotalCount negative); write path unchanged at ~3.2 ns/op |
| [#75](https://github.com/HdrHistogram/hdrhistogram-go/pull/75) | ✅ **MERGED** `048a618` | **PackedHistogram** — sparse memory variant ([details](#sparse--packed-histogram--the-memory-feature-2026-08)) |
| [#76–#80](experiments/GO-FUZZ-2026-10-07/STATUS.md) | ✅ **MERGED** | long-running fuzz CI and decoder hardening |
| [#81–#83](experiments/GO-FUZZ-2026-10-07/STATUS.md) | ✅ **MERGED** | packed rolling-window, merge/compact APIs and documentation |
| [#103](https://github.com/HdrHistogram/hdrhistogram-go/pull/103) | ✅ **MERGED** `5ffadfa` | decode, negative-value, boundary-max and dropped-count fixes |
| [#105](https://github.com/HdrHistogram/hdrhistogram-go/pull/105) | ✅ **MERGED** `de66007` | packed API and C/Java compatibility follow-up |
| [#108](https://github.com/HdrHistogram/hdrhistogram-go/pull/108) | ✅ **MERGED** `af6b2e5` | bounded percentile ranks for huge counts (P100 reaches the real maximum) |
| [#109](https://github.com/HdrHistogram/hdrhistogram-go/pull/109) | ✅ **MERGED** `f5e65c2` | `DecodePacked` reads legacy Go and shifted Java streams; dense `Decode` rejects overflowing counts |
| [#112](https://github.com/HdrHistogram/hdrhistogram-go/pull/112) | ✅ **MERGED** `8c2ddcc` | `Histogram.Clone`, `Snapshot.Validate`, consistent `Import`, ownership docs (closed #49's remaining triggers) |
| [#114](https://github.com/HdrHistogram/hdrhistogram-go/pull/114) | ✅ **MERGED** `1608007` | dense recording and merges reject total-count overflow |
| [#115](https://github.com/HdrHistogram/hdrhistogram-go/pull/115) | ✅ **MERGED** `f072b62` | `ValueAtPercentiles` blocked skip-scan — **~6x** (fleet) |
| [#116](https://github.com/HdrHistogram/hdrhistogram-go/pull/116) | ✅ **MERGED** `186f8b9` | `ValueAtPercentilesSlice` blocked skip-scan — **3-4x**, fewer allocations |
| [#117](https://github.com/HdrHistogram/hdrhistogram-go/pull/117) | ✅ **MERGED** `687f303` | packed last-hit write cache (bursty writes faster; random-write cost being re-measured) |
| [v1.4.0](https://github.com/HdrHistogram/hdrhistogram-go/releases/tag/v1.4.0) | 🚀 **RELEASED** `687f303` | all of the above since v1.3.0 |

### Rust — [HdrHistogram/HdrHistogram_rust](https://github.com/HdrHistogram/HdrHistogram_rust) (fork `fcostaoliveira/HdrHistogram_rust`)
| PR | State | What |
|----|-------|------|
| [#138](https://github.com/HdrHistogram/HdrHistogram_rust/pull/138) | ✅ **MERGED** | `value_at_quantiles`/`value_at_percentiles` single-pass batch API — +616% |
| [#139](https://github.com/HdrHistogram/HdrHistogram_rust/pull/139) | ⛔ **CLOSED** — superseded by #140 | iterate `counts[]` to elide bounds checks — read +5% (subsumed) |
| [#140](https://github.com/HdrHistogram/HdrHistogram_rust/pull/140) | ✅ **MERGED** | chunked skip-scan in `value_at_quantile` — read **+63%**, batch **+65%** (supersedes #139) |
| [#153](https://github.com/HdrHistogram/HdrHistogram_rust/pull/153) | ⛔ **CLOSED** — superseded by #154 | PackedHistogram on a stale fork base; reopened clean on `main` |
| [#154](https://github.com/HdrHistogram/HdrHistogram_rust/pull/154) | open (checked 2026-12-03) | **PackedHistogram** — sparse memory variant ([details](#sparse--packed-histogram--the-memory-feature-2026-08)) |

**Cross-port race + charts:** [`experiments/RACE.md`](experiments/RACE.md). Adversarial PR reviews
(three review skills: `review-hdrhistogram`, `hdr-reviewer-go`, `hdr-reviewer-rust`) caught 2 real
Go bugs pre-merge; see [`experiments/GO-PR-REVIEW-2026-07-02.md`](experiments/GO-PR-REVIEW-2026-07-02.md).
Full PR lineage: [`.workspace-memory/hdr-upstream-prs.md`](.workspace-memory/hdr-upstream-prs.md).

---

## Sparse / packed histogram — the memory feature (2026-08)

Dense HdrHistogram commits its full `counts[]` array up front (**~184 KB/histogram** at the
default latency config), regardless of how many buckets are ever populated. For the **many
sparsely-populated histograms** shape (per-endpoint / per-tenant / per-command / per-connection),
that footprint dominates the heap. Java has had a `PackedHistogram` for this for years; C, Go, and
Rust didn't — so this workspace added one to each, **byte-identical on the wire**.

| Port | PR | Memory win | Read path (sparse) | Verification | CI |
|------|----|-----------|--------------------|--------------|-----|
| **C** | [#150](https://github.com/HdrHistogram/HdrHistogram_c/pull/150), merged | 36×–1309× | blocked scan | 100% reachable lines · 3-mode libFuzzer · ASan/UBSan | — |
| **Go** | [#75](https://github.com/HdrHistogram/hdrhistogram-go/pull/75) | 36×–1308× | **1.3–2.5× faster** than dense | 100% reachable · differential + hostile fuzz · `-race` | ✅ 17/17 |
| **Rust** | [#154](https://github.com/HdrHistogram/HdrHistogram_rust/pull/154), open | up to 2355× | width-specialized blocked scan | 98.7% lines / 100% reachable · 2 fuzzers · clippy | ✅ 17/17 |

**Design (all three):** a sorted virtual-index vector + **adaptive 1/2/4/8-byte counts**, reusing
the dense bucket geometry; the standard **V2 (compressed) wire format is byte-identical** to the
dense encoder, so a packed histogram interoperates with every existing reader — no migration. It is
a *memory* feature (higher per-record cost), for the long tail of mostly-idle histograms.

Concretely: **100 per-endpoint histograms ≈ 18 MB → 14 KB**; Redis's per-command latency tracking
(~407 command histograms at `hdr_init(1, 1e9, 2)`) ≈ **9.6 MB → ~0.1–0.3 MB** (~30–100×).

---

## Competitor — [`iopsystems/histogram`](https://github.com/iopsystems/histogram) (Rust)

The closest alternative in this space (crate `histogram`, ~by the ex-Twitter Rezolus team; keyword
`hdrhistogram`). Same quantized-bucket idea, but a different sparse model. 4-way harness:
[`experiments/iop-vs-hdr/`](experiments/iop-vs-hdr/) (`run.sh`).

| Impl | Kind | Per-entry (sparse) | Dense footprint | Records sparsely? |
|------|------|--------------------|-----------------|-------------------|
| `hdr-dense` (`Histogram<u64>`) | dense `Vec<i64>` | — | `counts_len × 8` (committed) | n/a |
| **`hdr-packed`** (this repo) | **live sparse** | **adaptive 1–8 B** + 4 B idx (**5 B @ width 1**) | — | **yes, from the first sample** |
| `iop-dense` (`Histogram`) | dense `Box<[u64]>` | — | `total_buckets × 8` (committed) | n/a |
| `iop-sparse` (`SparseHistogram`) | **read-only snapshot** | 8 B `u64` + 4 B idx (**12 B**; 8 B for the `u32` variant) | — | **no — built from a dense histogram** |

**The key difference:** iop's `SparseHistogram` is a *columnar snapshot* with **no write path** — you
record into a dense `Histogram` (paying the full committed array) and convert with
`SparseHistogram::from(&dense)`, so it only saves memory *at rest / for serialization*.
`hdr-packed` records **sparsely live** and never materializes the dense array — sparse *while
recording* and at rest. It's also denser per entry (adaptive 1–8 B counts vs iop's fixed 8 B),
so at typical low counts a packed entry is ~1.6–2.4× smaller than an iop `SparseHistogram` entry.

**Measured** on three AWS instances (2026-08-26), `histogram` v1.5.0 vs HDR tip `386b655`
(PR #154, dense crate v7.6.0). Sparse latency-like workload: 4 M writes, 1 M percentile
queries, 1605 populated of 21504 buckets. Full diary: [`experiments/iop-vs-hdr/JOURNAL.md`](experiments/iop-vs-hdr/JOURNAL.md).

**Read latency — ns/query (lower is better):**

| impl | Intel GNR | AMD Zen 5 | ARM N-V2 |
|------|--:|--:|--:|
| `hdr-dense`  |   380 |  316 |    512 |
| `hdr-packed` |   408 |  299 |    597 |
| `iop-dense`  | 10602 | 8840 | 28955 |
| `iop-sparse` |  1238 |  936 |  1645 |

**Write latency — ns/op:** `hdr-dense` 1.8–4.0 · `hdr-packed` 29.9–52.7 · `iop-dense`
0.3–1.0 · `iop-sparse` no live write path (snapshot of a dense histogram).

**Memory (sparse workload, identical on every host):** `hdr-dense` 168 KB · **`hdr-packed`
11.13 KB** · `iop-dense` 168 KB · `iop-sparse` 18.81 KB.

**What the numbers say:**
- **`iop-dense` trades read for write to an extreme:** fastest write (~0.3–1 ns) but its
  `percentile()` costs **8.8–29 µs** — 28× (x86) to **57× (ARM)** slower than `hdr-dense`
  reads, at identical bucket count. The ARM amplification points at branchy scalar code.
- **`hdr-packed` strictly beats `iop-sparse`** on every comparable axis: **2.7–3.1× faster
  reads**, **1.7× smaller**, and it records *live* (iop-sparse can't).
- **`hdr-packed` gives a 15× memory cut (168→11 KB) at read parity with dense** (±7%; on
  Zen 5 it's actually *faster* than dense), paying a ~30–53 ns writer tax — the exact
  many-sparse-histograms trade it targets.

**Why iop-dense reads are slow — root cause (perf + source, `histogram-1.5.0/src/standard.rs`):**
its `percentile()` does **two full O(total_buckets) rescans per call** (total-count sum at
`:208`, min/max scan at `:221`) **plus a `Vec` and a `BTreeMap` heap allocation every query**.
HdrHistogram maintains `total_count` incrementally and does one cheap cumulative walk with no
allocation. A populated-bucket sweep (`src/bin/sweep.rs`) makes the complexity classes visible:

![read latency vs populated buckets](experiments/iop-vs-hdr/sweep_read_latency.png)

- **`iop-dense` read is FLAT** vs populated (O(total_buckets)) — Intel ~18–23 µs, AMD ~13–15 µs,
  ARM ~43 µs — *never* cheap, even for a near-empty histogram.
- **`hdr-dense` read is also flat but 4–7× tighter.** **`hdr-packed` and `iop-sparse` are
  O(populated)**; `hdr-packed` is the lowest curve on every arch and only crosses `hdr-dense`
  past ~68–87 % full.

**Fairness — iop's best case (batched):** a monitoring snapshot wants a *set* {p50,p99,p99.9},
and iop's batched `percentiles(&[…])` amortizes the two rescans + the alloc across the set
(~2.4–2.9×). Even so, per-snapshot (`src/bin/batched.rs`): **iop-dense batched stays 10× (x86)
to 19× (ARM) slower than hdr-dense**, and **iop-sparse batched still trails hdr-packed**
(e.g. AMD 1085 vs 1006 ns). HDR needs no batched variant — with no per-call rescan or
allocation, three singles cost the same as a batch would.

Reproduce via `experiments/iop-vs-hdr/run.sh` on any host. **2-minute read:**
[`experiments/iop-vs-hdr/SUMMARY.md`](experiments/iop-vs-hdr/SUMMARY.md) (comparison +
the portable last-hit write-cache optimization + a diagnosed upstream test flake).

---

## Who depends on these ports (downstream consumers)

Verified against each project's vendored `deps/`, `go.mod`, or `Cargo.toml` (primary sources;
unverifiable leads deliberately excluded). This is *why* each port is worth optimizing.

**C — [HdrHistogram_c](https://github.com/HdrHistogram/HdrHistogram_c)** (embedded/vendored directly):
- **Node.js core** — `deps/histogram/`, backs the `perf_hooks` Histogram API + `monitorEventLoopDelay()`.
- **Redis** (and forks **Valkey**, **KeyDB**) — `deps/hdr_histogram/`, per-command latency (`latency-tracking` / `LATENCY`).
- **wrk2** — Gil Tene's constant-throughput HTTP load tester. Also packaged on Conan Center / vcpkg.

**Go — [hdrhistogram-go](https://github.com/HdrHistogram/hdrhistogram-go)** (direct `go.mod` deps):
- Databases / platforms: **CockroachDB**, **Pebble**, **Jaeger** (CNCF), **Dgraph**, **Teleport**, **Dolt**.
- Benchmark tooling: PingCAP **go-ycsb**, ScyllaDB **scylla-bench**, Timescale **TSBS**, **redis-benchmark-go**, **NATS** latency-tests.

**Rust — [`hdrhistogram` crate](https://crates.io/crates/hdrhistogram)** (~108M downloads; direct `Cargo.toml` deps):
- **tokio-console**, **AWS Mountpoint for S3** / AWS SDK for Rust, **Meta** (Hack compiler `hackc`, Sapling/EdenFS), DataDog **glommio**, TiKV **raft-engine**, Jon Gjengset's **tracing-timing**.
- Rust load-testers: **rewrk**, **drill**, **mqttwrk**, **aquatic**, **aeron-rs**.

> Note: vegeta, k6, InfluxDB, and Nomad/Consul reimplement histograms natively and are **not**
> consumers; the JS (`HdrHistogramJS`) and Python (`HdrHistogram_py`) "ports" are independent
> reimplementations (AssemblyScript/Java lineage), **not** wrappers of `HdrHistogram_c`.

---

## The optimization loop

Defined in one place: [AGENTS.md, "The optimization loop"](AGENTS.md#the-optimization-loop).
In short: one idea, a coordinator, a population of three independent proposers, a ranked vote (lowest rank sum wins),
a benchmark against the same-day A/A noise floor, a second verification by profile or top-down
breakdown, and a record under `experiments/<EXP>/population/`. The coordinator's procedure and
the commands are in the `optimize` skill.

What has and has not been run under it is stated in
[AGENTS.md, "What ran before this rule"](AGENTS.md#what-ran-before-this-rule): EXP-001 to EXP-007
were single-agent experiments, and the scripted three-proposer "chair" pipeline this page used to
describe never produced a record and was removed.

A review modelled on the upstream maintainer's history is a separate step before a change is
proposed upstream ([AGENTS.md, "Before going upstream"](AGENTS.md#before-going-upstream)).

---

## Workspace Layout

```
HdrHistogram_c/                 submodule, fork fcostaoliveira/HdrHistogram_c, pinned at 8c4cdcc: the target
  src/hdr_histogram.c           record / percentile hot paths
  include/hdr/hdr_histogram.h   public struct and API
  test/hdr_histogram_perf.c     immutable write-path driver
  test/hdr_percentile_bench.c   immutable read-path driver
HdrHistogram_rust/              submodule, fork fcostaoliveira/HdrHistogram_rust (reference)
hdrhistogram-go/                submodule, fork fcostaoliveira/hdrhistogram-go at upstream v1.4.0 (reference)
AGENTS.md                       the rules, the loop, the pinned baseline and what is off-limits
docs/
  PARTICIPANTS.md               working here on your own machine
  MCP-SETUP.md, PERFORMANCE-MCP.md, TMA-REPORTING.md, PYROSCOPE.md, TOPDOWN-SHARED.md, BASELINES.md
experiments/
  EXPERIMENTS.md                append-only log
  SUMMARY.md                    maintainers' status table
  TEMPLATE.md                   copy for a new entry
  <EXP>/                        one folder per experiment (population/, bench-results/, profile-results/)
  POP-001/                      the first round run under the loop (Codex, REJECT)
  AGENT-PARITY-EVALS/           rule-recall checks for Claude and Codex (standing rules and the loop)
baselines/profiles/             folded reference profiles of the two drivers
scripts/
  build-bench.sh                configure and build the drivers and tests (COMPILER, HDR_DIR)
  run-bench.sh                  run both drivers pinned, print SUMMARY lines (BENCH_CPU, WRITE_ITERATIONS)
  run-profile.sh                perf record and report, no sudo (DRIVER, PROFILE_SECONDS)
  mcp-serve.sh                  launcher of the four MCP servers
  pyroscope.py, pyroscope_mcp.py, topdown_shared.py    profile and TMA helpers
  fleet-*.sh                    maintainers' harnesses for hosts that are not in this repository
.claude/
  CLAUDE.md                     imports AGENTS.md
  program.md                    catalogue of techniques and what was tried
  settings.json                 default model and command allow-list for Claude Code
  skills/<name>/SKILL.md        optimize, bench, profile, review-hdrhistogram, hdr-reviewer-go, hdr-reviewer-rust
.agents/skills                  symlink to .claude/skills, where Codex looks
.codex/config.toml, .mcp.json   MCP servers for Codex and for Claude Code
.workspace-memory/              maintainer state
```

---

## Quick Start

Not a maintainer (exercise participant, new team member, outside contributor)? Read
[docs/PARTICIPANTS.md](docs/PARTICIPANTS.md) first: it walks the same loop on your own machine,
without the benchmark fleet or the shared servers.

```bash
sudo apt-get install build-essential cmake zlib1g-dev    # Debian/Ubuntu; the build fails without zlib1g-dev
git clone --recurse-submodules https://github.com/redis-performance/hdr-agent-workspace.git
cd hdr-agent-workspace

# Build the benchmark + perf drivers (about a minute)
COMPILER=gcc scripts/build-bench.sh

# Correctness gate: before any timing, and again after every change
ctest --test-dir HdrHistogram_c/build/gcc --output-on-failure

# Baseline (write + read), pinned to one core. Use your own experiment id, never an existing one.
EXP=EXP-<id> TAG=baseline BENCH_CPU=<cpu> scripts/run-bench.sh

# Profile the write path (8 s sample; needs perf access, see docs/PARTICIPANTS.md)
EXP=EXP-<id> BENCH_CPU=<cpu> PROFILE_SECONDS=8 scripts/run-profile.sh

# A change is then made and judged as one round of the loop in AGENTS.md (the optimize skill).
```

- **How long the benchmark takes.** The write driver times 100 iterations of 400 M records and the
  read driver 23 runs of 1 M queries. A dry run on a laptop efficiency core took about 6 minutes
  of CPU time for the pair and 11 minutes of wall time while the machine was busy; a server core
  needs a few minutes. Each write iteration prints as it finishes; the read driver prints one
  line at the very end, so a silent minute or two there is not a hang.
- **What to compare.** `scripts/run-bench.sh` runs the drivers unmodified and adds two `SUMMARY`
  lines: for writes the median, min, max and CV of the per-iteration ops/sec, and for reads the
  queries per second over the whole process (the driver's own `best`/`mean` line has two decimals
  of M queries/sec, which is too coarse on a machine that reads below about 1 M/s).
- **Which code is the baseline.** The baseline is the commit the `HdrHistogram_c` submodule is
  pinned to, whatever a release is called in the prose on this page: `git -C HdrHistogram_c
  rev-parse --short HEAD` (`8c4cdcc` on 2 December 2026, which `git describe` reports as
  `0.11.9-24-g8c4cdcc`). The releases named elsewhere here (0.11.10, 0.12.x, PR #158 and others)
  are what those reports measured, not what a fresh clone builds. Every result file records the
  commit it ran, and a candidate is compared with that commit built on the same machine in the
  same session.
- **Reference TMA baselines** for the unmodified drivers, on the shared topdown server under
  `experiment=baseline-2026-12-02`: [docs/BASELINES.md](docs/BASELINES.md).
- **Experiment ids.** `EXP-NNN`, `M6-NNN`, `GO-EXP-NNN` and `RUST-EXP-NNN` are the maintainers'
  series; `EXP-001` to `EXP-007` exist (EXP-001 has a log entry but no folder: its raw output was not retained). Check `experiments/EXPERIMENTS.md` before taking a number.
  Participants use `EXP-<initials>-NN` ([docs/PARTICIPANTS.md](docs/PARTICIPANTS.md)).

---

## Experiments

All logged in [`experiments/EXPERIMENTS.md`](experiments/EXPERIMENTS.md);
[`experiments/SUMMARY.md`](experiments/SUMMARY.md) is the maintainers' status table.

The counts are of the C optimisation series only (`EXP-NNN` and `M6-NNN`); the Go and Rust
series (`GO-EXP`, `RUST-EXP`) are in the log and not counted here.

| Status | Count |
|--------|------:|
| Accepted | 4 |
| Rejected | 3 |
| Parked | 0 |
| In Progress | 2 |

Rounds run under the loop in AGENTS.md are not in this table; they are counted from the log
entries that link a `population/` folder. One so far: [POP-001](experiments/POP-001/README.md),
REJECT.

All of the experiments in the table predate the loop in AGENTS.md: they were single-agent experiments, most judged on one
or two A/B runs, and are kept as historical results
([what ran before this rule](AGENTS.md#what-ran-before-this-rule)). The four accepted ones are
merged upstream and are **not** in the pinned baseline, so they are off-limits for new experiments.

- **EXP-002** (ACCEPT) — widen the AVX2 percentile scan 4→16 int64/iter with a vector accumulator:
  read path +137% (gcc) / +144% (clang) on Cascade Lake, one A/B run at two-decimal resolution,
  percentile results bit-identical. Upstream [#138](https://github.com/HdrHistogram/HdrHistogram_c/pull/138), merged.
- **EXP-003→004** (ACCEPT) — software prefetch of `counts[]` ahead in the widened scan. Parked after
  Cascade Lake (gcc +8%, clang flat), then validated on a second microarchitecture (Granite Rapids:
  gcc +7.7% / clang +5.7%, three runs each). Upstream [#139](https://github.com/HdrHistogram/HdrHistogram_c/pull/139), merged.
- **EXP-006** (ACCEPT) — single-pass `hdr_value_at_percentiles`: batch +599% (12,357 → 86,403
  calls/s, one run). Upstream [#140](https://github.com/HdrHistogram/HdrHistogram_c/pull/140), merged.
- **EXP-007** (ACCEPT) — blocked skip-scan in the `hdr_value_at_percentiles` batch fast path: batch
  +134% (2.34×, 86.8K → 203.4K calls/s, two rounds) on a Granite Rapids host on top of #140.
  Upstream [#141](https://github.com/HdrHistogram/HdrHistogram_c/pull/141), merged.
- **EXP-001** (REJECT) — manual fusion of `counts_index_for`: gcc +5.9% but clang −12.1%. The raw
  benchmark output was not retained; the numbers are those of the log entry.
- **M6-EXP-001** (PROVISIONAL) — portable four-counter blocked percentile scan on Apple M6:
  preliminary read about +10% (0.20 → 0.22 Mq/s), write -0.12%. This commit (`9cf76b1`) is part of
  the pinned baseline. Paired measurements and cross-compiler validation were never completed.
  [M6 loop status](experiments/apple-m6/STATUS.md).
- **M6-002** (REJECT default) — immediate write-prefetch removal helps some hot
  distributions but fails the immutable write target (-0.87%) and regresses a
  supplemental read case. [Detailed results](experiments/apple-m6/M6-002/RESULT.md).
- **M6-003** (REJECT blanket flags) — O3/native show no robust write gain;
  ThinLTO helps hot writes but regresses low-precision reads.
  [Detailed results](experiments/apple-m6/M6-003/RESULT.md).
- **M6-004** (IN PROGRESS, last touched 2026-10) — masked-prefix width-32 scan: referee 0.22 -> 0.90
  Mq/s, write -0.076%; broader controls expose regressions just beyond the prefix.
  Not accepted. [Checkpoint](experiments/apple-m6/M6-004/RESULT.md).

The [M6 nine-agent population plan](experiments/apple-m6/population/PLAN.md) (2026-09-29) is the
one earlier round with a population and a ballot: six proposals, three rankers, aggregated by
median rank then rank sum. It was a planning round that chose what to measure next and accepted
nothing, and it predates the rule in AGENTS.md. Its follow-ups
([W1/W2 preparation](experiments/apple-m6/M6-WRITE-PREP/RESULT.md),
[write controls](experiments/apple-m6/M6-WRITE-CONTROLS/RESULT.md),
[case executor](experiments/apple-m6/M6-WRITE-EXECUTOR/RESULT.md),
[first measured qualification](experiments/apple-m6/M6-WRITE-MEASURE/RESULT.md),
[retry](experiments/apple-m6/M6-WRITE-MEASURE/RETRY-RESULT.md),
[W2 on current main](experiments/apple-m6/M6-W2-CURRENT/RESULT.md)) all stopped at the same
point: the same-binary A/A runs failed the ±1% precision gate (26 of 32 controls, then 14 of 32
on the retry), so no candidate was timed and no speedup is claimed.

---

## Ports

- **C** — the **focus** of the optimization loop (this workspace). Submodule `HdrHistogram_c/`
  (fork `fcostaoliveira/HdrHistogram_c`, upstream `HdrHistogram/HdrHistogram_c`).
- **Rust** — submodule `HdrHistogram_rust/` (fork `fcostaoliveira/HdrHistogram_rust`, upstream
  `HdrHistogram/HdrHistogram_rust`). Optimized: single-pass batch API (**#138 merged**) +
  chunked skip-scan (**#140 merged**); sparse **PackedHistogram** (#154, open on 2026-12-03).
- **Go** — submodule `hdrhistogram-go/` (fork `fcostaoliveira/hdrhistogram-go`, upstream `HdrHistogram/hdrhistogram-go`), pinned to upstream **v1.4.0** (`687f303`).
  The #57–#74 fixes and optimizations shipped in **v1.3.0**; sparse **PackedHistogram** (#75), its follow-ups,
  the correctness fixes and the #115–#117 speed-ups shipped in **v1.4.0** (2026-10-08). See
  [GO-MAINTAINER-2026-10-07](experiments/GO-MAINTAINER-2026-10-07/STATUS.md) for open follow-ups.

Accepted C wins are candidate cross-pollinations into the Rust/Go ports where the algorithm maps
(e.g. the percentile-scan structure); each port would get its own benchmark + validation before any change.

**Cross-port race** — identical-workload baseline of the three **official releases**
(C v0.11.10, Rust 7.5.4, Go v1.2.0) is in [`experiments/RACE.md`](experiments/RACE.md)
(drivers in [`race/`](race/)). Headline (a Granite Rapids host, single core; byte-identical results across ports):
- **Write**: C 409 M/s > Rust 0.86× > Go 0.73×.
- **Read 1 percentile**: C > Rust (1.39×) > **Go (5.3× behind C)** — Go's iterator-based `ValueAtPercentile` was the biggest gap (Go v1.2.0; v1.3.0 replaced it with a flat scan, and v1.4.0 makes the map multi-percentile read 4.2x to 5.7x faster than v1.3.0: [charts](experiments/GO-BENCH-1.3.0-VS-TIP-186f8b9-2026-10-08)).
- **Read all 7 (`value_at_percentiles`)**: twist — **C's native batch is the *slowest* (iterator, 81µs), slower than looping its own singular 7×**; Rust has no batch API (7× singular); Go's native batch beats its own singular loop.

---

## Inspiration

Directly inspired by **AutoKernel: Autonomous GPU Kernel Optimization via Iterative
Agent-Driven Search** (Jaber & Jaber, arXiv:2603.21331, 2026) — immutable benchmark harness,
multi-stage correctness before any measurement, git as the experiment ledger, a tiered
optimization playbook, and bottleneck classification to steer the next experiment. Sibling
workspace: `ffc-agent-workspace` (float parsing). This one adds a review step before going
upstream, derived from the HdrHistogram_c maintainer's review history.

## References

- HdrHistogram: <http://hdrhistogram.org>
- [HdrHistogram_c](https://github.com/HdrHistogram/HdrHistogram_c)
- Jaber & Jaber, [AutoKernel](https://arxiv.org/abs/2603.21331), arXiv, 2026

## C consumer hardening and compiler tradeoffs

The [native Intel/AMD/ARM report](experiments/C-HARDENING-2026-10-01/fleet/RESULTS.md)
compares Os/O3 on PR #158's `d21d084` revision, with Redis/Valkey integration,
final executable sizes, profiles, hardware/compiler inventories and core-pinning
methodology. GCC gains and Clang read regressions require conditional defaults;
no new optimization or accepted baseline change is recorded by this audit.

The [ARM Clang follow-up](experiments/C-ARM-CLANG-SCAN-2026-10-01/RESULTS.md)
finds a narrow unroll-control candidate: 2.120x full O3 read throughput, unchanged
write throughput and GCC/x86 code, with a small early-crossing cost. The broad
refactor was rejected. The review step could not run at the time (account quota), and the user
waived it for this one pull request: [#167](https://github.com/HdrHistogram/HdrHistogram_c/pull/167)
was opened at the user's request and merged upstream on 2026-10-02. Acceptance counts are unchanged.
