---
name: optimize
description: Coordinate one round of the optimization loop defined in AGENTS.md for HdrHistogram_c - brief, population of proposers, vote, benchmark gate, second verification, record. Use when asked to optimise, run a round, or try a performance idea.
---

# optimize: coordinate one round

You are the **coordinator** of one round of the loop in `AGENTS.md`, section "The optimization
loop". That section defines the stages, the vote and the accept rule; this file only gives the
procedure and the commands for this repository. If the two ever disagree, `AGENTS.md` wins.

You never write a proposal and never vote. Work from the repository root. `<EXP>` is the
experiment id (`EXP-<initials>-NN` for participants), `<cpu>` one logical CPU you keep for every
timed run (`BENCH_CPU`).

## 0. Before the round

```bash
git -C HdrHistogram_c rev-parse --short HEAD      # the baseline commit; never move the pin
COMPILER=gcc scripts/build-bench.sh               # needs cmake, gcc, zlib1g-dev
ctest --test-dir HdrHistogram_c/build/gcc --output-on-failure    # 6 of 6
scripts/mcp-serve.sh check
mkdir -p experiments/<EXP>/population
```

Consult `cpu-perf` (`library_status`, then `ask` with the real question) and note the calls for
the record (`docs/PERFORMANCE-MCP.md`). Read `experiments/EXPERIMENTS.md`, the off-limits table in
`AGENTS.md` and the non-starters in `.claude/program.md`: what they list is not a new idea.

## 1. Idea and A/A noise floor

One target row (`write` or `read`) and the evidence that it matters: a profile, a top-down
breakdown, or a baseline row (`baselines/profiles/*.folded`, `docs/BASELINES.md`, or your own run).

Measure the noise floor now, same binary, at least twice, same pin and settings:

```bash
EXP=<EXP> TAG=aa1 BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 scripts/run-bench.sh
EXP=<EXP> TAG=aa2 BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 scripts/run-bench.sh
```

`WRITE_ITERATIONS=30` bounds the write driver (its full run is 100 iterations); use the same
value for every run you compare and state it. Noise floor per row = (highest − lowest) / lowest
of the `SUMMARY write` medians and of the `SUMMARY read` K queries/sec. Details and what to do on
a hybrid or busy machine: `docs/PARTICIPANTS.md`.

## 2. Brief

Write `experiments/<EXP>/population/brief.md`: the target row and why, the baseline commit and
numbers, the noise floor per row with the run count, the machine (CPU model, core type, pinned
CPU, load, governor), the constraints (code rules and off-limits table in `AGENTS.md`, drivers
immutable, one change), what the log already tried, the cpu-perf findings, and the coordinator
and member agents with their models. End it with the proposal format: hypothesis (one falsifiable
sentence), the change (files and functions, as a diff or precise description), the expected
effect and where, the risk, how to prove it wrong.

## 3. Population

N members, N odd, default 3. Each gets only `brief.md` and read access to the source, not the
other proposals.

- Claude Code: one subagent per member.
- Codex, or any tool without subagents: one non-interactive run per member, for example

  ```bash
  codex exec -s read-only -o experiments/<EXP>/population/proposal-1.md \
    "You are population member 1. Read experiments/<EXP>/population/brief.md and the source it names. Return exactly one proposal in the format the brief ends with. Do not read other files under experiments/<EXP>/population/." </dev/null
  ```

  Run them one after another or in parallel, never while a timed run is in progress.

Save each as `proposal-<n>.md`, unedited.

## 4. Vote, and agreement

Give every member all proposals except its own and ask for a ballot: the others ranked best
first, and at most one blocking objection (correctness or measurement validity) with its reason.
Same mechanism as step 3; save the ballots verbatim in `votes.md`.

Tally in `votes.md`: each proposal's ranks, its rank sum, and the objections. Agreement and the revision rounds are decided as `AGENTS.md` says; record each
revision round (revised proposals as `proposal-<n>-r<k>.md`, new ballots) or "no agreement".

## 5. Benchmark

Implement the agreed proposal in a second checkout, so both binaries exist side by side:

```bash
git -C HdrHistogram_c worktree add -b exp/<EXP> "$PWD/../hdr-candidate" HEAD
# apply the change in ../hdr-candidate/src/ (atomic twins in lock-step), then:
HDR_DIR="$PWD/../hdr-candidate" COMPILER=gcc scripts/build-bench.sh
ctest --test-dir ../hdr-candidate/build/gcc --output-on-failure           # gate: 6 of 6
```

`git worktree add` writes under `.git` and next to the repository. A sandbox that keeps `.git`
read-only or allows writes only inside the repository (Codex `workspace-write` does both) refuses
it with "cannot lock ref" or "Read-only file system". Use a plain clone inside the workspace
instead, in the git-ignored `.tools/`, and that path wherever this file says `../hdr-candidate`:

```bash
git clone -q HdrHistogram_c .tools/hdr-candidate      # same commit; writes nothing under .git
HDR_DIR="$PWD/.tools/hdr-candidate" COMPILER=gcc scripts/build-bench.sh
ctest --test-dir .tools/hdr-candidate/build/gcc --output-on-failure
```

Say in the record which of the two was used.

Pointer or index arithmetic also needs the sanitizer build before any timing:

```bash
cmake -S ../hdr-candidate -B ../hdr-candidate/build/asan -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-sanitize-recover=all" -DHDR_HISTOGRAM_BUILD_PROGRAMS=ON
cmake --build ../hdr-candidate/build/asan -j && ctest --test-dir ../hdr-candidate/build/asan --output-on-failure
```

A change to encode/decode (`hdr_histogram_log.c`, `hdr_encoding.c`) or to the `counts[]` layout
also needs a short run of the three fuzzers (needs `clang`; about a minute):

```bash
C=../hdr-candidate; F="$PWD/../hdr-candidate/build/fuzz"; mkdir -p "$F"; fuzz_rc=0
for f in hdr_decode_fuzzer hdr_record_fuzzer log_reader_fuzzer; do
  clang -g -O1 -fsanitize=fuzzer,address,undefined -I $C/include -I $C/src $C/.clusterfuzzlite/$f.c \
    $(ls $C/src/*.c | grep -v no_op) -lz -lm -o "$F/$f" && (cd "$F" && ./$f -max_total_time=20) \
    || { fuzz_rc=1; echo "FUZZ GATE FAILED: $f" >&2; break; }
done
# Keep any reproducer: the checkout is removed at the end of the round.
for x in "$F"/crash-* "$F"/leak-* "$F"/timeout-* "$F"/oom-*; do
  [ -e "$x" ] && mkdir -p experiments/<EXP>/fuzz-crashes && cp "$x" experiments/<EXP>/fuzz-crashes/
done
(exit $fuzz_rc)    # the block's exit status: non-zero when a fuzzer failed to build or found something
```

Each must end with `Done N runs` and no sanitizer report, and the block must exit 0. A gate
failure ends the round as REJECT; name the saved reproducer in the record. Then time baseline (A) and candidate (B) interleaved,
A B B A at least, same pin and the same `WRITE_ITERATIONS` as the A/A runs:

```bash
EXP=<EXP> TAG=r1-A BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 scripts/run-bench.sh
EXP=<EXP> TAG=r2-B BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 HDR_DIR="$PWD/../hdr-candidate" scripts/run-bench.sh
EXP=<EXP> TAG=r3-B BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 HDR_DIR="$PWD/../hdr-candidate" scripts/run-bench.sh
EXP=<EXP> TAG=r4-A BENCH_CPU=<cpu> BENCH_TIMING=1 WRITE_ITERATIONS=30 scripts/run-bench.sh
```

Per row: the median of A, the median of B, the difference in percent, the noise floor beside it
(the A runs here count as further A/A runs: if they spread wider, the wider figure is the floor).
Apply the "Improvement?" rule of `AGENTS.md` to these numbers and nothing else.

## 6. Second verification

From the same two binaries, after the timed runs: the `profile` skill (sampling profile of both,
and the TMA collection). Compare the target symbol's share or the predicted top-down bucket with
what the hypothesis named. If the machine refuses hardware counters, record the exact refusal and
the `unavailable` TMA tree (`docs/PARTICIPANTS.md`); the verdict is then no stronger than PARK.

## 7. Verdict and record

- ACCEPT: commit on the `exp/<EXP>` branch of the candidate checkout. Do not move the submodule pin.
- REJECT or PARK: nothing is committed in `HdrHistogram_c`.
- Always: save the diff as `experiments/<EXP>/candidate.diff` (`git -C <candidate checkout> diff`)
  and any fuzzer reproducer (`experiments/<EXP>/fuzz-crashes/`) first, then
  `git -C HdrHistogram_c worktree remove --force "$PWD/../hdr-candidate"` (or
  `rm -rf .tools/hdr-candidate` for the clone). `--force` deletes untracked files, crash files
  included.

`experiments/<EXP>/` then holds `population/brief.md`, `population/proposal-<n>.md`,
`population/votes.md`, `candidate.diff`, `bench-results/`, `profile-results/` (or the refusal),
and a `README.md` from `experiments/TEMPLATE.md`. Append the log entry to
`experiments/EXPERIMENTS.md` with the verdict and a link to the folder. Participants do not edit
`experiments/SUMMARY.md` or the README counts.
