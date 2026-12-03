---
name: profile
description: Capture a sampling profile and a top-down (TMA) breakdown of an HdrHistogram_c benchmark driver (scripts/run-profile.sh, topdown), and record unavailable when the machine refuses hardware counters. Use for the second verification of a round or to find the hot symbol.
---

# profile: sampling profile and TMA of a driver

Used for the second verification of a round (`AGENTS.md`, "The optimization loop", step 8) and to
find the hot symbol. Profile the same binaries that were timed, after the timed runs.

## Sampling profile

```bash
EXP=<EXP> BENCH_CPU=<cpu> PROFILE_SECONDS=8 scripts/run-profile.sh                 # write row
EXP=<EXP> BENCH_CPU=<cpu> PROFILE_SECONDS=8 DRIVER=read scripts/run-profile.sh     # read row
EXP=<EXP> BENCH_CPU=<cpu> PROFILE_SECONDS=8 HDR_DIR="$PWD/../hdr-candidate" scripts/run-profile.sh
```

No sudo: it needs `kernel.perf_event_paranoid` 2 or lower and stops with the reason otherwise.
It captures `cycles:u` with `--call-graph dwarf,16384` (`PERF_CALLGRAPH=fp|lbr` to change) and
writes the top symbols, a `perf stat` block and the `perf script` text to
`experiments/<EXP>/profile-results/`. Fold and compare with `scripts/pyroscope.py`
(`fold`, `top-file`, `diff-file`; `docs/PARTICIPANTS.md`, "Profile").

Symbols to look for: `hdr_record_values`, `counts_index_for`, `counts_inc_normalised`,
`normalize_index`, `update_min_max` (write); `get_value_from_idx_up_to_count`,
`hdr_value_at_percentile(s)` (read). Unexpected symbols (memcpy, libc) are a finding.

## TMA

While the driver runs pinned to a core, as a separate command:

```bash
uvx --from topdown-profiler==0.3.3 topdown collect --process <hdr_histogram_perf|hdr_percentile_bench> \
  --level 1 --duration 10s --db experiments/<EXP>/tma.db --label experiment=<EXP> \
  --label variant=<baseline|candidate> --label row=<write|read> --label node=<neutral name> --label platform=<generic arch>
```

The `topdown` MCP server offers the same as `collect_topdown`. Validity check, labels and the
report format: `docs/PARTICIPANTS.md` ("TMA") and `docs/TMA-REPORTING.md`.

## When the machine refuses

`perf_event_paranoid` above 2 without root, or no hardware counters: do not work around it.
Record the command, the first line of its error, and the TMA tree with all four categories
`unavailable` (`docs/PARTICIPANTS.md`, "When perf is not permitted"). The round's verdict is then
no stronger than PARK.

## Report

```
Top symbols (<row>, baseline -> candidate):
  N.N% -> N.N%  <symbol>
perf stat: instructions/cycle, branch-miss rate, cache-miss rate (baseline, candidate)
TMA tree, baseline and candidate, or `unavailable` and the reason
```
