# Working here without the fleet

For anyone running an experiment in this workspace who is not a maintainer: an exercise
participant, a new team member, an outside contributor. It says what you need, what to do when a
shared service is not available to you, and which maintainer rules do not apply to you.
[AGENTS.md](../AGENTS.md) still holds for everything else.

## Get the code

```bash
git clone --recurse-submodules https://github.com/redis-performance/hdr-agent-workspace.git
```

No GitHub account or SSH key is needed. Work in your own fork or a private copy; the submodule
remotes are not yours to push to. Nothing is opened upstream unless a maintainer asks for it.

## What you need

- A C toolchain and CMake, as in AGENTS.md, and [uv](https://docs.astral.sh/uv/) for the MCP
  servers ([MCP-SETUP.md](MCP-SETUP.md)).
- Linux `perf` with counter access for profiles and TMA. Check before you start:
  `cat /proc/sys/kernel/perf_event_paranoid`. At 2 or lower, `scripts/run-profile.sh` and the
  `perf record` below work without root; for TMA use 1 or lower
  (`sudo sysctl kernel.perf_event_paranoid=1`). Debian and Ubuntu ship 3 or 4, which refuses
  everything without root. It is a system setting, and yours to decide on your own machine;
  [When perf is not permitted](#when-perf-is-not-permitted) says what to record otherwise.
- Hardware counters. Most cloud VMs, containers and laptops under a hypervisor do not expose
  them. Apple silicon has its own path in topdown-profiler and is not comparable with Linux TMA.

## Which rules change for you

| Maintainer rule | For you |
|---|---|
| Benchmarks run on the benchmark fleet, never a workstation | Run on the machine you have. State the CPU model, the core you pinned to, and what else was running. A result from an untuned machine can support a decision only with its own measured noise floor (an A/A run of the same binary). |
| Read the `.workspace-memory` and handoff files at session start | Skip them. They are maintainer state. Read AGENTS.md, the experiment log and the experiment template. |
| A minimum model for every agent | Use the agent you have, and name it and its version in the report. |
| Token ledger in each experiment record | Fill it if your agent reports usage; otherwise write "not recorded". |

Everything about method stays: a correctness gate before any measurement, the benchmark harness
left unedited, repeated and interleaved runs, variance reported, negative results recorded.

## The loop, step by step

Times are from a dry run on a busy laptop (hybrid x86, efficiency core); an idle machine is
faster. Budget the benchmark first: an A/A pair plus three interleaved runs per variant is eight
runs, which is why `WRITE_ITERATIONS` exists.

| Step | Command | Time |
|---|---|---|
| Clone | `git clone --recurse-submodules ...` | under a minute |
| Build | `COMPILER=gcc scripts/build-bench.sh` | about a minute |
| Correctness gate | `ctest --test-dir HdrHistogram_c/build/gcc --output-on-failure` (6 tests) | seconds |
| One benchmark run | `EXP=<id> TAG=<label> BENCH_CPU=<cpu> BENCH_TIMING=1 scripts/run-bench.sh` | a few minutes on a server core; 6 minutes of CPU and 11 of wall time on a busy laptop efficiency core |
| MCP servers | `scripts/mcp-serve.sh check`, then approve them in your agent ([below](#mcp-servers-in-your-agent)) | a minute |

The build prints two `-Wcalloc-transposed-args` warnings from the test sources with recent gcc;
they are harmless. `ctest` must report 6 of 6 passed.

**The baseline** is the commit the `HdrHistogram_c` submodule is pinned to
(`git -C HdrHistogram_c rev-parse --short HEAD`), built on your machine in the same session as the
candidate. Not a release named in the README, and not a number from another machine.

**The harness** is `test/hdr_histogram_perf.c` (write) and `test/hdr_percentile_bench.c` (read).
Never edit them. `scripts/run-bench.sh` runs them unmodified and adds the lines to compare:

```text
SUMMARY write: iterations=100 median=... min=... max=... mean=... cv=...% (ops/sec)
SUMMARY read: 23000000 queries in ... s wall = ... K queries/sec (whole process, warm-up included)
```

Compare the write **median** and the read **K queries/sec**. The read driver's own `best`/`mean`
line prints two decimals of M queries/sec; on a machine that reads around 0.1 M/s that is one
significant digit, so do not base a verdict on it. The write driver prints a line per iteration;
the read driver is silent until its single line at the end.

`WRITE_ITERATIONS=30` stops the write driver after 30 of its 100 iterations. Use it to fit more
interleaved runs into the time you have, use the same value for every run you compare, and state
it in the report.

### A/A noise floor

Before any candidate: run the **same binary** at least twice, back to back, same pin, same
settings. The noise floor of a path is the spread of its summary statistic across those runs:

```text
noise floor % = (highest - lowest) / lowest * 100      # write medians; read K queries/sec
```

Report it per path, with the run count. A candidate difference smaller than the noise floor is
"no measurable effect on this machine", whatever its sign. The maintainers' thresholds in
AGENTS.md (accept at +2%, under 1% is noise) only mean something when your floor is below them:
with a floor above 2% the honest verdicts are *reject* or *park* (inconclusive here, needs a
quieter machine), never *accept*. The baseline runs of the interleaved series below count as
further A/A runs: if they spread wider than the first pair, the wider figure is the floor.

### A noisy or hybrid machine

The maintainers measure on dedicated servers. On a laptop or a shared box:

- **Pick one logical CPU and keep it** for every run you compare (`BENCH_CPU=<cpu>`, which is
  `taskset -c`). On a hybrid Intel CPU, performance and efficiency cores are different machines:
  `cat /sys/devices/cpu_core/cpus /sys/devices/cpu_atom/cpus` lists them (`lscpu -e=CPU,CORE,MAXMHZ`
  elsewhere). Never compare a run on one type with a run on the other, and name the type in the
  report.
- **Avoid a busy SMT sibling**: `cat /sys/devices/system/cpu/cpu<N>/topology/thread_siblings_list`.
- **Look at the load first** (`uptime`) and close what you can. With `BENCH_TIMING=1` each driver
  reports `real`, `user` and `sys` seconds: when `real` is well above `user + sys`, something else
  had the core and the run measures the scheduler. Repeat it, or report it as it is; do not drop it
  silently.
- **Interleave** baseline and candidate (A B B A, or A A B B A B) so thermal and frequency drift
  hit both. Never compare against a number from an earlier session.
- You probably cannot fix the frequency governor or turbo without root. Record them instead:
  `cat /sys/devices/system/cpu/cpu<N>/cpufreq/scaling_governor`. On a laptop, stay on mains power.
- A pin is not isolation. State what else was running; the A/A floor is what makes the result
  usable.

### One experiment

1. **Consult `cpu-perf`** on the actual question (`library_status`, then `ask`) and note the call
   and what it changed ([PERFORMANCE-MCP.md](PERFORMANCE-MCP.md)). **Hypothesis**: one falsifiable
   sentence, written before the change.
2. **Change** a second checkout, so baseline and candidate binaries exist side by side:

   ```bash
   git -C HdrHistogram_c worktree add -b exp/<id> "$PWD/../hdr-candidate" HEAD
   # edit ../hdr-candidate/src/..., then:
   HDR_DIR="$PWD/../hdr-candidate" scripts/build-bench.sh
   ```

   `HDR_DIR` is honoured by `build-bench.sh`, `run-bench.sh` and `run-profile.sh`. In the worktree
   the optional google-benchmark target is skipped; the two drivers and the tests build.
3. **Gate**: `ctest --test-dir ../hdr-candidate/build/gcc --output-on-failure`. A failure ends the
   experiment as a reject; never time broken code. Pointer or index arithmetic also needs the
   sanitizer build in `.claude/skills/optimize.md`.
4. **Timed runs**, interleaved, at least three per variant:

   ```bash
   EXP=<id> TAG=r1-A BENCH_CPU=<cpu> BENCH_TIMING=1 scripts/run-bench.sh
   EXP=<id> TAG=r2-B BENCH_CPU=<cpu> BENCH_TIMING=1 HDR_DIR="$PWD/../hdr-candidate" scripts/run-bench.sh
   ```

   Report every run, the median per variant, the difference, and the noise floor beside it.
5. **Profile and TMA** of both binaries, after the timed runs (next two sections).
6. **Verdict**: accept, reject or park, with the reason. A rejection is a result. Without a
   profile the "profile shifted" part of the accept bar cannot be met, so the strongest verdict
   on a machine without counters is *park*.
7. **Record** it ([What to hand in](#what-to-hand-in)), and remove the worktree when done:
   `git -C HdrHistogram_c worktree remove ../hdr-candidate`.

## Profile

After the timed runs, from the same binary, pinned to a core:

```bash
perf record -e cycles:u -F 999 --call-graph dwarf,16384 -o run.data -- taskset -c <cpu> timeout -s INT 8 <binary> <args>
perf script -i run.data > run.script
scripts/pyroscope.py --json push run.script --perf-script --sample-rate 999 --dry-run   # threads and sample counts
scripts/pyroscope.py fold run.script > run.folded
scripts/pyroscope.py top-file run.folded          # self and total share per function, and unrooted_pct
scripts/pyroscope.py diff-file baseline.folded candidate.folded
```

Keep the window short. `--call-graph dwarf,16384` copies 16 KB of stack per sample: a capture of a
whole driver run (100 s and about 4 minutes) is several GB, while about 8 seconds gave 128 MB and
is plenty for a loop that repeats. Hence the `timeout` above.

`EXP=<id> BENCH_CPU=<cpu> PROFILE_SECONDS=8 scripts/run-profile.sh` (`DRIVER=read` for the read
path, `HDR_DIR=` for the candidate) runs the same bounded capture without sudo, and writes the top
symbols, a `perf stat` counter block and the `perf script` text next to them.

None of this needs a server. If `unrooted_pct` is high, the stacks were cut short: build with
`-fno-omit-frame-pointer` and capture with `--call-graph fp`, and say so in the report.

The shared Pyroscope server ([PYROSCOPE.md](PYROSCOPE.md)) is optional. Without access, skip the
push and write "not pushed: no server access" in the report. Ask whoever gave you the task if you
are meant to have access.

## TMA

Every report needs the classification in [TMA-REPORTING.md](TMA-REPORTING.md). Start the
benchmark pinned to a core, then, while it runs:

```bash
uvx --from topdown-profiler==0.3.3 topdown collect --process <binary name> --level 1 --duration 10s \
  --db experiments/<EXP>/tma.db --label experiment=<EXP> --label variant=baseline --label row=<write|read> \
  --label git=<HdrHistogram_c short sha> --label node=<generic name> --label platform=<generic arch>
uvx --from topdown-profiler==0.3.3 topdown query --run-id <run id> --db experiments/<EXP>/tma.db
```

- **Always pass `--label node=` and `--label platform=`** with a neutral alias (`laptop-1`,
  `x86_64-meteor-lake`). By default topdown writes the machine's hostname into `node`, and into
  `platform` when it finds no cloud instance type. A pushed run is visible to every tenant of the
  shared server, and host names do not belong in a report either.
- **`--process` matches every command line that contains the name**, the collector's own and a
  wrapping shell included. Use the exact binary name (`hdr_histogram_perf`,
  `hdr_percentile_bench`), make sure no other copy is running (`pgrep -a hdr_`), and start the
  benchmark and the collection as separate commands or from a script, not from one long shell
  line that contains the name, or that shell is counted too.
- **Check the run before you trust or push it.** Every interval must have all four shares, summing
  to about 100:

  ```bash
  uvx --from topdown-profiler==0.3.3 topdown export --run-id <run id> --db experiments/<EXP>/tma.db -o run.json
  ```

  In `run.json`, every `timestamp` under `samples` must carry all four level-1 metric names, and
  their values must sum to 100 within a few points. On a shared machine, another user of the
  counters (someone's `perf stat --topdown -a`, for example) makes perf drop columns, and topdown
  0.3.3 then files the surviving value under the wrong category. `topdown query` shows only the
  run's averages and hides this. A run that fails the check is discarded and collected again;
  say so in the report.

The `topdown` MCP server offers the same as `collect_topdown`, `list_profiling_runs` and
`query_bottlenecks`. ARM Linux reports level 1 only.

If the collection says "No samples collected" on an ARM host, take the level-1 shares from perf
directly and keep the raw output:

```bash
perf stat --topdown -I1000 -x, -p <pid> 2> experiments/<EXP>/tma-raw.csv   # stop it with Ctrl-C
```

If you cannot collect at all, the report still carries the tree, with every category
`unavailable` and the reason:

```text
Pipeline Slots (100%) — <architecture / workload / baseline>
├── Frontend_Bound      unavailable
├── Bad_Speculation     unavailable
├── Backend_Bound       unavailable
└── Retiring            unavailable
Reason: perf_event_paranoid=4 and no root on this machine. Needed: a level-1 collection of
<binary> pinned to one core, baseline and candidate.
```

## When perf is not permitted

`perf_event_paranoid` above 2 and no root (a managed laptop, a shared box, most containers), or
no hardware counters at all (most VMs). `scripts/run-profile.sh` stops with the value; plain
`perf record` says "Access to performance monitoring and observability operations is limited".

Do not work around it: no sudo you were not given, no copied `perf` binary, no numbers from
another machine, no sample shares or instruction counts dressed up as TMA. The experiment is
still valid with these in the report:

- **Profile**: `unavailable`, the exact reason (`kernel.perf_event_paranoid=4, no root`), the
  command you tried and the first line of its error, and what would be needed (the command above
  on both binaries).
- **TMA**: the tree above with all four categories `unavailable` and the same reason.
- **Pyroscope** and **shared topdown**: `not pushed: nothing captured`.
- **Verdict**: from the timed runs and the noise floor alone, and no stronger than *park* for a
  change that looks like a win (step 6 above).

What you can still show, labelled as code generation evidence and not as a profile: that the
change reached the hot function, from the disassembly of the two timed binaries (the drivers
link the library statically):

```bash
objdump -d --no-show-raw-insn HdrHistogram_c/build/gcc/test/hdr_histogram_perf \
  | awk '/<hdr_record_values(\.[a-z0-9.]+)?>:/,/^$/' > base.s   # same for ../hdr-candidate, then diff
```

The pattern also catches the `.part.N` and `.cold` pieces the compiler splits a function into.

## Shared topdown server (optional)

A shared server holds TMA runs pushed from many machines, so yours can be compared with others'
and with the reference baselines. It is optional. The organiser hands out the credentials, which
go into the private file outside the repository described in
[TOPDOWN-SHARED.md](TOPDOWN-SHARED.md); the server is never named in the repository or a report.

```bash
scripts/topdown_shared.py status                         # configured? reachable? which user
scripts/topdown_shared.py push RUN_ID --db experiments/<id>/tma.db     # a run you collected locally
scripts/topdown_shared.py call list_profiling_runs '{"last_hours":168}'
```

- The list and query tools default to the **last 24 hours, by the run's start time**. To see
  older runs or the baselines, pass `last_hours`, for example `'{"last_hours":168}'`. An empty
  list without it does not mean the server is empty.
- Reference TMA baselines, labelled `experiment=baseline-2026-12-02`, are listed in
  [BASELINES.md](BASELINES.md). They describe the machines they were taken on; your own baseline
  on your own machine is still the one your candidate is compared with.
- The list returns at most the 20 most recent matches and is not separated by tenant: everyone
  can read everyone's runs. Filter by labels as well as time, and select by run id once you have it:

  ```bash
  scripts/topdown_shared.py call list_profiling_runs '{"last_hours":168,"labels":{"tenant":"hdr","experiment":"<id>","row":"write"}}'
  ```

- Push only a run that passed the validity check and carries neutral `node` and `platform` labels
  ([TMA](#tma)).
- Without credentials, or with nothing collected: write "not pushed" and the reason.

## MCP servers in your agent

```bash
scripts/mcp-serve.sh check     # versions, storage, and whether the optional servers are configured
```

- **Claude Code**: start `claude` once from the repository root and approve the project servers
  (`cpu-perf`, `topdown`, `pyroscope`, `topdown-shared`). Until then `claude mcp list` shows them
  as "Pending approval", and the agent has none of their tools.
  `.claude/settings.json` selects the maintainers' model. If your account does not have it, start
  with your own (`claude --model <model>`) and name it in the report.
- **Codex**: trust the project when Codex asks; it reads `.codex/config.toml` only then. Check
  with `/mcp` inside a session: `codex mcp list` shows the servers of your user configuration and
  may not list the project's.
- A server of the same name in your own user configuration (`cpu-perf` and `topdown` are likely
  ones) conflicts with the project's. Claude reports it under "Conflicting scopes"; remove or
  rename yours for the exercise so the pinned version is the one in use.
- `pyroscope` and `topdown-shared` start without credentials and offer only a status tool that
  says "not configured". That is the expected state without access.
- If a server will not start, record the exact failure; do not skip the consultation silently.

## What to hand in

- One folder `experiments/<id>/` holding the raw result files (`bench-results/`,
  `profile-results/`, the TMA database or raw output) and a `README.md` written from
  [the experiment template](../experiments/TEMPLATE.md): the exact commands, the machine, the
  baseline commit, the run count, the noise floor, every run, the result, the profile and TMA
  (or `unavailable` and why), the decision and the paths you rejected.
- One entry in the experiment log: append `## <id> — <date> — <title>` to
  [experiments/EXPERIMENTS.md](../experiments/EXPERIMENTS.md) with the hypothesis, the headline
  numbers, the verdict and a link to the folder. The log is append-only: add at the end, change
  nothing above.
- Do not edit `experiments/SUMMARY.md` or the counts in the README; they track the maintainers'
  accepted baseline.

**Identifier**: `EXP-<your initials>-01`, then `-02`. `EXP-NNN`, `M6-NNN`, `GO-EXP-NNN` and
`RUST-EXP-NNN` are the maintainers' series; never reuse or continue them. Initials can collide
between participants: if `experiments/EXP-<initials>-01` or that label on a shared server already
exists and is not yours, use your GitHub handle instead (`EXP-<handle>-01`). Use the same
identifier for the folder, the log entry, the `EXP=` variable and the `experiment=` label.
