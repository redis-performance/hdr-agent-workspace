---
name: bench
description: Build and run the HdrHistogram_c write and read benchmark drivers (scripts/build-bench.sh, scripts/run-bench.sh), with pinning, bounded runs, the A/A noise floor and interleaved baseline/candidate runs. Use when asked to benchmark or time a change.
---

# bench: time the write and read rows

The rule for judging the numbers is in `AGENTS.md`, "The optimization loop" (steps 6 and 7).
This file is only the commands.

1. Build and gate (needs `cmake`, `gcc`, `zlib1g-dev`):

   ```bash
   COMPILER=gcc scripts/build-bench.sh
   ctest --test-dir HdrHistogram_c/build/gcc --output-on-failure      # 6 of 6
   ```

   A second checkout is built with `HDR_DIR=<path>` and gated with
   `ctest --test-dir <path>/build/gcc --output-on-failure`.

2. One run, both rows, pinned:

   ```bash
   EXP=<EXP> TAG=<label> BENCH_CPU=<cpu> BENCH_TIMING=1 scripts/run-bench.sh
   ```

   - `WRITE_ITERATIONS=30` stops the write driver after 30 of its 100 iterations. Use the same
     value for every run you compare and state it.
   - `HDR_DIR=<path>` runs another checkout's binaries. `COMPILER=clang` for the clang build.
   - Output goes to `experiments/<EXP>/bench-results/<timestamp>-<compiler>-<label>.txt`.

3. Compare these two lines, nothing else:

   ```text
   SUMMARY write: iterations=... median=... (ops/sec)
   SUMMARY read: 23000000 queries in ... s wall = ... K queries/sec
   ```

   The read driver's own `best`/`mean` line has two decimals of M queries/sec and is too coarse
   below about 1 M/s.

4. A/A noise floor: the same binary at least twice; (highest − lowest) / lowest per row.
   Baseline and candidate: interleaved A B B A in the same session, median per variant.

Notes:

- The write driver prints a line per iteration; the read driver is silent until its single last
  line. A full pair takes a few minutes on a server core and about 11 minutes on a busy laptop
  efficiency core.
- With `BENCH_TIMING=1`, `real` well above `user + sys` means the core was shared: repeat the run
  or report it as it is.
- On a hybrid CPU keep one core type for all runs (`docs/PARTICIPANTS.md`).
- The drivers need no privileges and are never edited.

Report per row: every run, the median per variant, the difference in percent, and the noise floor.
