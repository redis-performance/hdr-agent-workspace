# POP-001 — 2026-12-03 — Unsigned recording range check

**Target** — GCC write throughput. The reference write profile attributes 92.72% inclusive sample share to `hdr_record_values`. [Brief and reference evidence](population/brief.md)

**Population** — The coordinator and all three members used Codex (codex-cli 0.172.0). Every run header named `gpt-6.2-sol`. The supervising session started the three independent parallel proposal runs and separate ballot runs because sandboxed Codex cannot start another Codex run over the network. Each proposer received only the brief and source read access, wrote in isolation, and completed before the coordinator saw the proposals. Each ballot run received the brief and the two other proposals. [Population records](population/)

**Vote** — Proposals 1, 2 and 3 scored 3, 2 and 4. Proposal 2 won outright without objections or revision. [Ballots and tally](population/votes.md)

**Hypothesis and change** — A single unsigned value guard removes one conditional branch and improves write throughput beyond the A/A noise floor. The change updates both `hdr_record_values` and `hdr_record_values_atomic` in `src/hdr_histogram.c`. [Proposal 2](population/proposal-2.md) · [Candidate diff](candidate.diff)

## Benchmark

| Run | Write median (ops/s) | Read (K queries/s) | Pre-run load (1 / 5 / 15 min) |
|---|---:|---:|---|
| [aa1](bench-results/20261203-035142-gcc-aa1.txt) | 298,818,602 | 179.6 | 4.71 / 2.53 / 1.79 |
| [aa2](bench-results/20261203-035434-gcc-aa2.txt) | 279,246,327 | 184.6 | 2.05 / 2.30 / 1.84 |
| [r1-A](bench-results/20261203-040342-gcc-r1-A.txt) | 315,078,552 | 182.1 | 4.09 / 2.59 / 2.12 |
| [r2-B](bench-results/20261203-040627-gcc-r2-B.txt) | 304,145,366 | 185.5 | 2.72 / 2.44 / 2.13 |
| [r3-B](bench-results/20261203-040912-gcc-r3-B.txt) | 308,866,278 | 186.3 | 1.71 / 2.12 / 2.05 |
| [r4-A](bench-results/20261203-041155-gcc-r4-A.txt) | 311,607,788 | 179.7 | 1.87 / 1.98 / 2.00 |

| Row | Compiler | A median (2 runs) | B median (2 runs) | Change | Noise floor |
|---|---|---:|---:|---:|---:|
| Write (ops/s) | GCC 15.2.0 | 313,343,170 | 306,505,822 | −2.1821% | 12.8318% |
| Read (K queries/s) | GCC 15.2.0 | 180.9 | 185.9 | +2.7640% | 2.7840% |

Change is `(B/A − 1) × 100`. Noise is `(highest − lowest) / lowest × 100` over aa1, aa2, r1-A and r4-A. The A/A pair alone gave 7.01% write and 2.78% read. The write target missed the improvement gate. The read row showed no regression. Raw files retain real/user/sys splits. The largest wall-time excess over user plus sys in the interleaved runs was 0.485 s (r2-B read).

## Machine and commands

The machine was an x86-64 Intel Core Ultra 7 155U (Meteor Lake), with logical CPU 8 pinned on a single-thread efficiency core and the `powersave` governor. Turbo was enabled per the brief. An unrelated sanitizer reproduction used about one and a half cores, and another agent's benchmark may also have been running on other cores. Pre-run uptime was saved for each tag under [population](population/).

The baseline was `8c4cdcc064484711c187a83eb4b4b6931c2eb1d0`, built with GCC 15.2.0 in RelWithDebInfo (`-O2 -g -DNDEBUG`). The sandbox's read-only Git metadata and checkout write boundaries called for a plain clone.

```bash
COMPILER=gcc scripts/build-bench.sh
ctest --test-dir HdrHistogram_c/build/gcc --output-on-failure
git clone -q HdrHistogram_c .tools/hdr-candidate
# Apply the two guard edits in the clone.
HDR_DIR="$PWD/.tools/hdr-candidate" COMPILER=gcc scripts/build-bench.sh
ctest --test-dir .tools/hdr-candidate/build/gcc --output-on-failure

# Run uptime before each invocation and save per tag.
export EXP=POP-001 BENCH_CPU=8 BENCH_TIMING=1 WRITE_ITERATIONS=30
TAG=aa1 timeout 1200 scripts/run-bench.sh
TAG=aa2 timeout 1200 scripts/run-bench.sh
TAG=r1-A timeout 1200 scripts/run-bench.sh
TAG=r2-B HDR_DIR="$PWD/.tools/hdr-candidate" timeout 1200 scripts/run-bench.sh
TAG=r3-B HDR_DIR="$PWD/.tools/hdr-candidate" timeout 1200 scripts/run-bench.sh
TAG=r4-A timeout 1200 scripts/run-bench.sh
```

## Correctness

- CTest passed 6/6 for baseline and candidate.
- A standalone assertion check, built with GCC and linked to each build's static library, passed for both APIs. It checked return values, total counts and the accepted buckets at `INT64_MIN`, `-1`, zero, the configured maximum (10,000) and one above.
- `hdr_init` and `hdr_alloc` use `hdr_calculate_bucket_config`, which requires a positive lowest discernible value and a maximum at least twice that value for supported arithmetic inputs. All three decoders call `hdr_init`. Preallocated initialization uses the same invariant when supplied a calculated configuration.
- ASan/UBSan and fuzz gates were inapplicable because the change only affects value validation.

## cpu-perf consultation

The initial coordinator `library_status` and two `ask` calls, inputs and limits are recorded in the brief. Around 04:15 UTC, the coordinator asked what removing a branch can establish when timing falls within the baseline spread and perf is refused. The context included the CPU and pin, compiler, medians, percentages, floors and kernel setting. The call used `max_passages=2` and reported 247/287 sources indexed and 20,216 passages. The Linux manual says the setting can “restrict access to the performance counters.” The retrieved passages explain access restrictions and provide no evidence of a throughput effect from this change. The measured timing gate determined the verdict. [Initial consultation](population/brief.md#cpu-perf-consultation) · [perf_event_open(2)](https://man7.org/linux/man-pages/man2/perf_event_open.2.html) · [Linux perf tutorial](https://perfwiki.github.io/main/tutorial/)

## Second verification

Sampling attempts used the timed write binaries:

```bash
EXP=POP-001 BENCH_CPU=8 PROFILE_SECONDS=8 scripts/run-profile.sh
EXP=POP-001 BENCH_CPU=8 PROFILE_SECONDS=8 HDR_DIR="$PWD/.tools/hdr-candidate" scripts/run-profile.sh
```

Both returned the same first error line:

```text
ERROR: kernel.perf_event_paranoid=4: unprivileged perf is not permitted on this machine.
```

For each variant, the timed write driver ran via `taskset -c 8` during the TMA attempt:

```bash
timeout 30 uvx --from topdown-profiler==0.3.3 topdown collect --process hdr_histogram_perf \
  --level 1 --duration 10s --db experiments/POP-001/tma.db --label experiment=POP-001 \
  --label variant="$variant" --label row=write --label node=local --label platform=x86_64
```

Both TMA attempts exited 2 at the same first error line (private path prefix redacted):

```text
error: failed to open file `[redacted]/sdists-v9/.git`: Read-only file system (os error 30)
```

```text
Pipeline Slots (100%) — x86-64 / write / baseline
├── Frontend_Bound      unavailable
├── Bad_Speculation     unavailable
├── Backend_Bound       unavailable
└── Retiring            unavailable
Pipeline Slots (100%) — x86-64 / write / candidate
├── Frontend_Bound      unavailable
├── Bad_Speculation     unavailable
├── Backend_Bound       unavailable
└── Retiring            unavailable
```

The TMA launcher stopped at the read-only cache before collection. Hardware-counter access is also unavailable with `perf_event_paranoid=4` and no root. Sampling or level-1 capture would require counter access on the two pinned timed binaries. Pyroscope and shared topdown received no data because nothing was captured.

### Code generation evidence

Ran `objdump -d --no-show-raw-insn` on each timed `build/gcc/test/hdr_histogram_perf`, filtering with `awk '/<hdr_record_values(\.[a-z0-9.]+)?>:/,/^$/'`. The baseline uses `test; js` and `cmp; jl`, followed by a jump to `hdr_record_values.part.0`. The candidate uses `cmp; jb` and falls through into bucket indexing in the same function. The emitted value check has one fewer conditional branch. [Baseline assembly](codegen/base.s) · [Candidate assembly](codegen/cand.s)

## Verdict — REJECT

The candidate's write median fell 2.1821%. Acceptance requires a write gain of at least 2% and above the 12.8318% noise floor. The candidate diff was retained and the clone removed.

## Notes from the supervising session

Added after the coordinator finished, by the session that started the Codex runs (Claude Code).
Nothing above was edited.

- **How the round was run.** Four kinds of non-interactive `codex exec` runs with stdin closed
  and no approval override: the coordinator for steps 0 to 2 (`-s workspace-write`), three
  proposers in parallel (`-s read-only`, the command in the `optimize` skill, each writing to a
  directory outside the repository), three ballot runs in parallel (`-s read-only`), and the
  coordinator again for steps 4 to 7 (`-s workspace-write`). The coordinator wrote the brief,
  `votes.md`, the candidate, this README and the log entry; the proposals and ballots are the
  members' output, unedited.
- **Numbers recomputed from the raw files.** Write: A = (315,078,552 + 311,607,788) / 2 =
  313,343,170; B = (304,145,366 + 308,866,278) / 2 = 306,505,822; change −2.18%. Noise floor
  over the four baseline runs (315,078,552 − 279,246,327) / 279,246,327 = 12.83% (7.01% for
  the first pair alone). Read: A = 180.9, B = 185.9, change +2.76%; floor (184.6 − 179.6) /
  179.6 = 2.78%. They match the tables above. Step 7 of the loop asks for at least +2% and more
  than the floor on the write row; the write row moved the other way and by less than the
  floor, so the verdict is REJECT and step 8 does not decide anything. The read row's +2.76% is
  inside its own floor and is not a result.
- **The two B runs were each slower than both A runs of the interleaved series** on the write
  row, but the first A/A pair, taken twenty minutes earlier with the same binary, was slower
  than all four. On this machine the write row cannot resolve a change of a few percent in
  either direction with two runs per variant.
- **TMA refusal.** The coordinator's TMA attempt stopped inside its sandbox (read-only package
  cache) before reaching the machine. The same collection was repeated outside the sandbox
  after the round, on the timed baseline binary pinned to CPU 8, and the machine refused it:

  ```text
  Error: perf_event_paranoid=4 (too restrictive). Run: sudo sysctl kernel.perf_event_paranoid=1
  ```

  The candidate checkout had already been removed, so the candidate was not attempted again.
  The setting was not changed. The four categories stay `unavailable` for both variants.
- **Other load.** Besides the unrelated sanitizer job, the supervising session made two short
  Codex calls (a model-label check and one eval case) that ended around 04:03 UTC and may have
  overlapped the first seconds of r1-A. No other run of this record overlapped a Codex call
  from this session.
- **Prior work.** The agreed change is the same predicate as the "M6 W2" preparation in the
  [log](../EXPERIMENTS.md) (September and October 2026, Apple silicon), which showed the saved
  instruction but was never timed or decided. This is its first timed verdict, on one x86-64
  efficiency core with GCC. It is not in the off-limits table.
- **Not done.** No Clang build, no sanitizer build (the coordinator judged the change to be
  value validation, not index arithmetic), no profile, no TMA, nothing pushed to a shared
  server. The boundary-value check mentioned under Correctness was run by the coordinator and
  its source was not kept.
