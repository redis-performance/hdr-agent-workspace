# Skill: bench

Run the HdrHistogram_c benchmark drivers and report results.

## Steps

1. Build with current source:
   ```bash
   COMPILER=gcc EXP=EXP-NNN scripts/build-bench.sh
   ```
2. Run both paths:
   ```bash
   EXP=EXP-NNN scripts/run-bench.sh           # write (hdr_histogram_perf) + read (hdr_percentile_bench)
   ```
3. Repeat for clang:
   ```bash
   COMPILER=clang EXP=EXP-NNN scripts/build-bench.sh
   COMPILER=clang EXP=EXP-NNN scripts/run-bench.sh
   ```
4. Report write-path ops/sec and read-path throughput, gcc and clang.

## Output Format
```
WRITE path — hdr_record_value (ops/sec)
  gcc   : <baseline> → <after>   (+N.N%)
  clang : <baseline> → <after>   (+N.N%)

READ path — hdr_value_at_percentile
  gcc   : <baseline> → <after>   (+N.N%)
  clang : <baseline> → <after>   (+N.N%)
```

## Notes
- **Always measure base vs patch back-to-back in the SAME session.** Cross-session
  baselines drift a few % and fabricate fake wins.
- The bench drivers need no privileges. `run-profile.sh` needs perf access, not sudo
  (`kernel.perf_event_paranoid` 2 or lower).
- Compare the `SUMMARY write` median and the `SUMMARY read` K queries/sec that `run-bench.sh`
  prints; the read driver's own two-decimal line is too coarse below about 1 M queries/sec.
- A run takes minutes (100 write iterations, then a read driver that is silent until its last
  line). `WRITE_ITERATIONS=N` bounds the write driver for screening.
- Run 3× and take the median if variance > 5%.
- Pin to a core (`BENCH_CPU=<N>`) on a noisy box to cut variance; `BENCH_TIMING=1` shows whether
  the core was shared (real well above user+sys).
