# POP-001 — C histogram write path

Coordinator: Codex (GPT-6, exact serving variant undisclosed). The population will consist of three independent non-interactive runs of the same Codex agent and model. Each member receives only this brief and read access to the source.

An earlier agent's attempt at this round was abandoned before the population stage. Nothing from it is used, and every measurement in this record is from this session. The repository reference evidence below predates this round and motivates the workload choice.

## Target and reference evidence

Target the `write` median in `hdr_histogram_perf`, which repeatedly calls `hdr_record_value`. The hot path is in [hdr_histogram.c](../../../HdrHistogram_c/src/hdr_histogram.c). Running `scripts/pyroscope.py top-file baselines/profiles/write.folded` on the [reference profile](../../../baselines/profiles/write.folded) showed 92.72% inclusive sample share in `hdr_record_values`, 52.56% self share in `counts_inc_normalised`, 9.38% in `get_bucket_index` and 8.69% in `update_min_max`. Unrooted share was 0%.

The separate Arm Neoverse-V2 [reference baseline](../../../docs/BASELINES.md#write), on the same C commit, averages 83.5% Retiring, 8.7% Frontend_Bound, 7.8% Backend_Bound and 0.0% Bad_Speculation over three write runs. These values describe the reference machine. Local profile and all four local TMA categories are unmeasured at this stage. The local kernel reports `perf_event_paranoid=4`.

## Local baseline and correctness

Baseline `8c4cdcc064484711c187a83eb4b4b6931c2eb1d0`, clean C source. `COMPILER=gcc scripts/build-bench.sh` succeeded with GCC 15.2.0 in RelWithDebInfo (`-O2 -g -DNDEBUG`). CTest passed 6/6 in `HdrHistogram_c/build/gcc`. The build wrote generated artifacts there. `scripts/mcp-serve.sh check` reported cpu-perf 0.1.1, topdown-profiler 0.3.3 (SQLite), and configured Pyroscope and topdown shared services.

Machine: x86-64 Intel Core Ultra 7 155U, hybrid. The kernel reports CPUs 0–3 as performance and 4–13 as efficiency. Logical CPU **8** is in the efficiency set and its thread-sibling list is just `8`, avoiding SMT sibling contention. Both runs used CPU 8 with the `powersave` governor and turbo enabled. Another, unrelated job (a sanitizer reproduction using about one and a half cores, and possibly another agent's benchmark) is running on other cores of this machine.

| Run | Pre-run uptime and load averages (1, 5, 15 min) | Write median (ops/s) | Read (K queries/s) |
|---|---|---:|---:|
| [aa1](../bench-results/20261203-035142-gcc-aa1.txt) | [03:51:42, up 7 days 10:40](uptime-aa1.txt), 4.71 / 2.53 / 1.79 | 298,818,602 | 179.6 |
| [aa2](../bench-results/20261203-035434-gcc-aa2.txt) | [03:54:34, up 7 days 10:43](uptime-aa2.txt), 2.05 / 2.30 / 1.84 | 279,246,327 | 184.6 |
| Two-run median | | 289,032,464.5 | 182.1 |
| **A/A noise floor** | **(highest − lowest) / lowest × 100** | **7.01%** | **2.78%** |

Ran `uptime` immediately before each `EXP=POP-001 TAG=<aa1|aa2> BENCH_CPU=8 BENCH_TIMING=1 WRITE_ITERATIONS=30 timeout 1200 scripts/run-bench.sh`. Both used the same binaries and each read result covers 23 million queries including warm-up. Real/user/sys seconds were 44.192/43.691/0.027 and 45.017/44.993/0.006 for write, and 128.092/128.032/0.007 and 124.595/124.540/0.007 for read. The largest wall-time excess over user plus sys was 0.474 s. The spread is retained as measured. The timing split alone cannot identify the cause of the variation.

## cpu-perf consultation

Codex via cpu-perf MCP, 2026-12-03 UTC. `library_status({})` at approximately 03:51 returned list revision `3f2337bf7cb1` (2026-11-22), 247/287 indexed sources, including 17 partial, with 20,216 passages and semantic retrieval enabled.

- `ask` at approximately 03:51, `max_passages=3`. What evidence should POP-001 proposers require for a portable HdrHistogram_c write-path gain, given the hot counter increment in the reference profile and a shared hybrid CPU for A/A? How can we distinguish instruction reduction, scheduling interference and a change in memory behavior? Context supplied: Pinned HdrHistogram_c 8c4cdcc, GCC 15.2.0 RelWithDebInfo -O2 -g -DNDEBUG, Intel Core Ultra 7 155U x86_64 CPU 8 (single-thread efficiency core), powersave, turbo enabled. hdr_histogram_perf loops on hdr_record_value. Repository folded sample shares: hdr_record_values 92.72% inclusive, counts_inc_normalised 52.56% self, update_min_max 8.69% self. Separate Arm Neoverse-V2 reference TMA write averages 83.5% Retiring, 8.7% Frontend_Bound, 7.8% Backend_Bound, 0.0% Bad_Speculation. Two local pinned A/A runs pending, 30 write iterations and 23M read queries each, real/user/sys collected; unrelated sanitizer job on other cores and possible concurrent benchmark.
- `ask` at approximately 03:57, `max_passages=3`. What measurement evidence can distinguish descheduling from on-core variation in this A/A pair, and what does top-down Retiring establish about a write-path optimization hypothesis? Context updated to include completed runs, exact medians and real/user/sys timings shown above.

Both calls treated the context as search text. The first returned general hybrid and workload context without evidence that identifies the cause of the hotspot. The second returned Intel's definition of Retiring: an operation is classified by whether it “eventually gets retired (committed).” By inference, the reference Retiring share alone cannot establish how much work a change would remove. Use a mechanism-specific prediction and verify it on the actual timed binaries. The retrieval gave no basis for attributing local A/A spread to scheduling, frequency, or memory effects. The decoder source was blocked (HTTP 403), and the Arm methodology landing page yielded no downloadable text. [Intel Optimization Reference Manual, p. 760](https://cdrdv2.intel.com/v1/dl/getContent/671488?explicitVersion=true&fileName=248966-Software-Optimization-Manual-V1-048.pdf#page=760)

## Constraints and prior work

- Propose one library change. Keep both benchmark drivers immutable. Preserve behavior, honor `normalizing_index_offset` in direct counter reads, keep atomic twins in lock-step, avoid signed shifts, and reuse `HDR_LIKELY` and `HDR_UNLIKELY`. Fixes require a regression test. [C rules](../../../AGENTS.md#code-rules-c)
- Apply the complete off-limits table, including already-merged scan widening, prefetch, single-pass batch and skip-scan work, scalar and offset-safe dispatch, later architecture-specific scan changes, and merged hardening, packed and API changes. Check baseline history and upstream before submitting a proposal. [Pinned baseline and exclusions](../../../AGENTS.md#the-pinned-baseline-and-what-is-off-limits)
- EXP-001 manually fused `counts_index_for`. It was rejected after a Clang regression despite a GCC improvement. M6-002 removed immediate write prefetch and failed the write gate. The M6 W1/W2 measurement qualification failed its precision guard. Packed write investigations rejected branchless binary search, a last-hit cache, prefetching search descendants, and linear search. [Experiment log](../../EXPERIMENTS.md) · [Known non-starters](../../../.claude/program.md#known-non-starters-do-not-retry)
- A later candidate must pass all six CTests before timing, with sanitizers for pointer or index arithmetic and the three fuzzers for encode/decode or counts-layout changes. Use the same CPU and settings in interleaved A/B runs. The target must improve by at least 2% and by more than its noise floor, with no other row regressing by more than 1% beyond its noise floor. Confirm the mechanism independently from the timed binaries. [Optimization loop](../../../AGENTS.md#the-optimization-loop)

## Proposal format

Return exactly one proposal with these five parts.

1. Hypothesis in one falsifiable sentence.
2. Change, naming the files and functions, as a diff or precise description.
3. Expected effect and where it should be observed.
4. Risk.
5. How to prove the hypothesis wrong.
