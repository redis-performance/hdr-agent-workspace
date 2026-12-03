## EXP-NNN — YYYY-MM-DD — [short title]

<!-- Maintainers: next free EXP-NNN (check EXPERIMENTS.md and the folders here).
     Participants: EXP-<initials>-NN, see docs/PARTICIPANTS.md. -->

<!-- One round of the loop in AGENTS.md, "The optimization loop". That section defines the stages
     and the accept rule; this template only lists what the record holds. -->

**Target row**: write | read
**Idea and evidence**: [what, and the profile / top-down / baseline row that says it matters]
**Population**: [N members, agent and model of each, and of the coordinator] — records in `population/`
**Vote**: [rank sum per proposal, objections, revision rounds, or "no agreement"]
**Hypothesis of the agreed proposal**: [one falsifiable sentence]
**Files changed**: `HdrHistogram_c/src/hdr_histogram.c` lines N–M (+ `include/hdr/hdr_histogram.h` if struct)
**Atomic twin updated**: yes/no — [which variant]

### Benchmark (same session, interleaved)
| Row   | Compiler | Baseline median (runs) | Candidate median (runs) | Δ%   | Noise floor % |
|-------|----------|------------------------|-------------------------|------|---------------|
| write | gcc      | (ops/sec)              |                         |      |               |
| read  | gcc      | (K queries/sec)        |                         |      |               |

### Machine and noise floor
- CPU model, core type and the logical CPU pinned to; what else was running; governor.
- Baseline commit (`git -C HdrHistogram_c rev-parse --short HEAD`), compiler and build type.
- A/A noise floor per path: N runs of the same binary, (highest − lowest) / lowest. Fleet runs: the
  interleaved baseline spread.

### cpu-perf consultation
UTC time, agent, server version, tools and inputs, findings with source URLs, limits, and what
it changed (docs/PERFORMANCE-MCP.md). Or the exact connection failure.

### Second verification: profile (baseline and candidate)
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
- fuzz (three fuzzers, short run): PASS | NOT RUN (no encode/decode or counts-layout change) | FAIL

**Verdict**: ACCEPT / REJECT / PARK / no agreement
**Reason**: [one or two sentences, with the numbers the rule was applied to]

### Before going upstream (maintainer sessions only)
- Review skill verdict and the path of the saved reviewer output, or "not proposed upstream".
