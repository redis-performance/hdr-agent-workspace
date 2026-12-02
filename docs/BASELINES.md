# Reference TMA baseline, 2026-12-02

6 top-down (TMA) runs of this workspace's unmodified benchmarks, taken on one reference machine and
stored on the shared topdown server ([TOPDOWN-SHARED.md](TOPDOWN-SHARED.md)) with the label
`experiment=baseline-2026-12-02`. They are there so that your own run has something to stand next to: collect
yours the same way, push it, and compare.

A TMA run says how the pipeline slots were spent. It is not a timing result and decides nothing
about speed; the timed benchmark protocol does that ([TMA-REPORTING.md](TMA-REPORTING.md)).

## What was measured

| | |
|---|---|
| Date | 2026-12-02 |
| Hardware class | Arm Neoverse-V2, bare metal, 96 cores, one thread per core, one NUMA node |
| System | Linux 6.14 (aarch64), glibc 2.39 |
| Compiler | gcc 13.3.0 |
| Collector | topdown-profiler 0.3.3, which runs `perf stat --topdown` (perf 6.17.9) on the process |
| Level | 1. On this CPU `perf stat --topdown` has no deeper level; `--level 2` and above return the same four shares |
| Workspace commit | `a108255` |
| HdrHistogram_c commit | `8c4cdcc` |
| Build | `COMPILER=gcc scripts/build-bench.sh`, which is CMake `RelWithDebInfo`: `-O2 -g -DNDEBUG -std=c99`, no `-march` |
| Pinning | `taskset -c 90`; the core was idle before every run |
| Window | 10 one-second intervals, started 5 to 14 s after the driver. Both drivers repeat one loop for far longer than that (write about 100 s, read about 3 min 45 s on this machine), so the window is inside the measured loop |
| Repetitions | 3 per row, each a new process |
| Machine state | Not dedicated. Another benchmark job ran on other cores; 1-minute load average 1.5 to 2.2 at the start of the runs. Counting was per process |

Every run carries these labels: `experiment=baseline-2026-12-02`, `variant=baseline`, `row=<row>`,
`git=<HdrHistogram_c short sha>`, `workspace_git`, `host=neoverse-v2-metal`, `rep=1|2|3`, `build=relwithdebinfo-gcc`,
`compiler=gcc-13.3.0`, `pinned_cpu=90`. The server adds `tenant=hdr`.

## Rows

- `write`: `hdr_histogram_perf`, the write-path driver (`hdr_record_value` in a loop). Process name for `--process`: `hdr_histogram_perf`.
- `read`: `hdr_percentile_bench`, the read-path driver (`hdr_value_at_percentile` over seven percentiles). Process name: `hdr_percentile_bench`.

## Results

Percent of pipeline slots. Each run's value is the mean of its one-second intervals; the first line
of a table is the mean of the three runs and, in brackets, their lowest and highest. The identifiers
are the run ids on the shared server.

### `write`

| | Retiring | Frontend_Bound | Backend_Bound | Bad_Speculation |
|---|---|---|---|---|
| mean of 3 (range) | **83.5** (83.5 to 83.6) | **8.7** (8.0 to 9.3) | **7.8** (7.1 to 8.5) | **0.0** (0.0 to 0.0) |
| rep 1: `8b246321-828f-4352-bd0f-fc006d9597b6` | 83.5 | 8.0 | 8.5 | 0.0 |
| rep 2: `5d36ddc9-f449-4553-bf9c-756ff3f08640` | 83.6 | 8.7 | 7.7 | 0.0 |
| rep 3: `20ea7a39-3c33-4421-a884-6d0f1bfafc51` | 83.6 | 9.3 | 7.1 | 0.0 |

### `read`

| | Retiring | Frontend_Bound | Backend_Bound | Bad_Speculation |
|---|---|---|---|---|
| mean of 3 (range) | **59.4** (58.6 to 59.9) | **40.4** (39.9 to 41.5) | **0.1** (0.1 to 0.1) | **0.1** (0.1 to 0.1) |
| rep 1: `f5828c9a-762c-48be-8d1e-8e797df55589` | 58.6 | 41.5 | 0.1 | 0.1 |
| rep 2: `a0235803-2f5d-421d-a1ea-43e6f9b494b8` | 59.9 | 39.9 | 0.1 | 0.1 |
| rep 3: `0e491f9b-91c0-4b53-a2cf-f1330e849b5b` | 59.9 | 39.9 | 0.1 | 0.1 |

The largest difference between repetitions of one row is 1.6 points (`read`, Frontend_Bound).
A difference between your run and the baseline that is no larger than the range in its row is not a finding.

- Between repetitions of `write`, Frontend_Bound and Backend_Bound trade about 1.3 points while Retiring stays at 83.5 to 83.6. Inside one run the intervals agree to 0.1 point, so the difference comes with each new process, not from noise in the window. A fourth process, measured later while checking the commands below, gave Frontend_Bound 7.2 and Backend_Bound 9.5 (Retiring 83.3), outside the range of the three. Read a difference of up to 2.5 points in those two categories as nothing.
- In `read` rep 1 the intervals wander between 55.8 and 59.6 Retiring, while reps 2 and 3 are flat at 59.9. The cause was not established (the machine was shared). Treat 1.5 points as the floor for this row.

## Find the runs

The server lists by start time and defaults to the last 24 hours, so always pass `last_hours`
(8760 is one year):

```bash
scripts/topdown_shared.py call list_profiling_runs '{"last_hours": 8760, "labels": {"experiment": "baseline-2026-12-02", "tenant": "hdr"}}'
scripts/topdown_shared.py call list_profiling_runs '{"last_hours": 8760, "labels": {"experiment": "baseline-2026-12-02", "tenant": "hdr", "row": "write"}}'
scripts/topdown_shared.py call get_funnel '{"run_id": "8b246321-828f-4352-bd0f-fc006d9597b6", "level": 1}'
scripts/topdown_shared.py call query_bottlenecks '{"last_hours": 8760, "min_percentage": 0, "labels": {"experiment": "baseline-2026-12-02", "tenant": "hdr", "row": "write"}}'
```

The other workspaces' baselines carry the same `experiment` label; `tenant` keeps the list to this
one. The list shows ids, start times and process names, not labels, and at most the 20 most recent
matches: add `row` to narrow it, and take the row of a run id from the tables above.

## Compare your run

Collect with the same row, window and labels of your own (`experiment=<EXP>`, `row=<row>`), push it
(`scripts/topdown_shared.py push <run id> --db experiments/<EXP>/tma.db`), then compare by run id,
baseline first:

```bash
scripts/topdown_shared.py call compare_runs '{"run_id_a": "8b246321-828f-4352-bd0f-fc006d9597b6", "run_id_b": "<your pushed run id>"}'
scripts/topdown_shared.py call compare_funnel '{"run_id_a": "8b246321-828f-4352-bd0f-fc006d9597b6", "run_id_b": "<your pushed run id>", "label_a": "baseline-2026-12-02", "label_b": "<EXP>", "level": 1}'
```

Two baseline repetitions against each other show what "no difference" looks like:

```bash
scripts/topdown_shared.py call compare_runs '{"run_id_a": "8b246321-828f-4352-bd0f-fc006d9597b6", "run_id_b": "5d36ddc9-f449-4553-bf9c-756ff3f08640"}'
```

`compare_by_labels` takes the latest run that matches each label set, which may be someone else's.
Use run ids when it matters.

## Collect the same way

```bash
COMPILER=gcc scripts/build-bench.sh
B=HdrHistogram_c/build/gcc/test

taskset -c <cpu> $B/hdr_histogram_perf > /dev/null &        # row=write; or $B/hdr_percentile_bench for row=read
BP=$!
sleep 5
uvx --from topdown-profiler==0.3.3 topdown collect --process hdr_histogram_perf --level 1 --duration 10s \
  --db experiments/<EXP>/tma.db --label experiment=<EXP> --label variant=candidate --label row=write \
  --label git=<HdrHistogram_c short sha> --label node=<generic name> --label platform=<generic arch>
kill $BP
```

## Caveats

- The reference hardware differs from yours. Compare shapes, not absolute numbers: which category
  dominates, and which way a category moves between your baseline and your candidate on your own
  machine. A share on another CPU, compiler or kernel is a different measurement.
- TMA is not a timing result. Slot shares add up to 100%, so one share falling makes the others
  rise. A higher Retiring share alone is not a speed-up.
- Level 1 only. There are no Memory_Bound, Core_Bound or other children in these runs.
- Three repetitions on a shared machine. The range in each table is all that is known about
  variation; it is not a confidence interval.
- `perf stat --topdown` on this CPU rotates three counter groups, each counting about a third to
  two thirds of the time. When another user of the counters is active on the machine, intervals
  come back with shares missing, and topdown 0.3.3 then files the value under the wrong category.
  Every baseline run was checked: each interval has four shares that sum to 100 (within 3). Check
  yours the same way before you compare: `topdown export --run-id <id> --db <db> -o run.json`, then
  every `timestamp` in `samples` must have all four metric names. `topdown query` shows only the
  run's averages and hides this.
- topdown matches `--process` against every command line on the machine, its own included, so the
  `pid` label lists the benchmark and the collector. Start the benchmark and the collection from a
  script, not from one long shell command that contains the process name, or that shell is counted too.
- By default topdown labels a run with the machine's hostname (`node`, and `platform` when it finds
  no cloud instance type). Pass `--label node=<generic name> --label platform=<generic arch>`, as
  above, before pushing a run to a shared server.
- Run ids are the server's. The local ids from the collection machine are in each run's
  `source_run_id` label.


## Reference sampling profiles

`baselines/profiles/<row>.folded` holds one folded-stack CPU profile per benchmark row, captured on the same
hardware class as the TMA baseline (`perf record`, then `scripts/pyroscope.py fold`). They need no server:

```bash
scripts/pyroscope.py top-file  baselines/profiles/<row>.folded                      # where the time goes
scripts/pyroscope.py diff-file baselines/profiles/<row>.folded your-capture.folded  # against your own capture
```

Captured 2026-11-30 and 2026-12-01 at the library commit named above. A profile from other hardware or another
compiler is a map of where to look, not a number to match: capture your own baseline on your machine before
you compare a candidate against anything.
