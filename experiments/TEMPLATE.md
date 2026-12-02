## EXP-NNN — YYYY-MM-DD — [short title]

<!-- Maintainers: next free EXP-NNN (check EXPERIMENTS.md and the folders here).
     Participants: EXP-<initials>-NN, see docs/PARTICIPANTS.md. -->

**Target path**: write | read
**Tier / Technique**: [e.g. Tier 1 — 1a. Fuse counts_index_for]
**Hypothesis**: [one falsifiable sentence]
**Files changed**: `HdrHistogram_c/src/hdr_histogram.c` lines N–M (+ `include/hdr/hdr_histogram.h` if struct)
**Atomic twin updated**: yes/no — [which variant]

### Step 1: Benchmark (same-session, base vs patch)
| Path  | Compiler | Before        | After         | Δ%   |
|-------|----------|---------------|---------------|------|
| write | gcc      | (ops/sec)     |               |      |
| write | clang    |               |               |      |
| read  | gcc      |               |               |      |
| read  | clang    |               |               |      |

### Machine and noise floor
- CPU model, core type and the logical CPU pinned to; what else was running; governor.
- Baseline commit (`git -C HdrHistogram_c rev-parse --short HEAD`), compiler and build type.
- A/A noise floor per path: N runs of the same binary, (highest − lowest) / lowest. Fleet runs: the
  interleaved baseline spread.

### cpu-perf consultation
UTC time, agent, server version, tools and inputs, findings with source URLs, limits, and what
it changed (docs/PERFORMANCE-MCP.md). Or the exact connection failure.

### Step 2: Profile (top symbols, after)
```
perf report excerpt + IPC / branch-miss / cache-miss
```

### TMA classification (baseline and candidate)
```
The tree from docs/TMA-REPORTING.md for each, with run ids and capture commands;
or all four categories `unavailable` and the reason.
```
Pushed: Pyroscope labels / shared topdown run ids, or "not pushed" and the reason.

### Correctness
- ctest: PASS (n/n) | FAIL
- ASan/UBSan: PASS | FAIL | N/A
- fuzz: PASS | NOT RUN (not codec/layout) | FAIL

### Adversarial review (review-hdrhistogram)
- Verdict: MERGE-READY | NEEDS WORK — [blocking items if any]

**Decision**: accept / reject / park
**Reason**: [one or two sentences]
**Upstream**: [PR # if opened, or "held — reason"]

### Token cost
| Phase | Agent | Model | in | out | $ |
|-------|-------|-------|----|----|---|
