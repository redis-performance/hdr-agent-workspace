#!/usr/bin/env bash
# Run the HdrHistogram_c benchmark drivers and save timestamped output.
#
# Two paths are measured:
#   WRITE path — hdr_histogram_perf       (hdr_record_value throughput, ops/sec)
#   READ  path — hdr_percentile_bench     (hdr_value_at_percentile throughput)
#
# The drivers are the immutable referee and are run unmodified. This script only pins them,
# shows their output as it arrives and adds "SUMMARY" lines computed from that output.
#
# How long it takes: the write driver times 100 iterations of 400 M records and the read driver
# 23 runs of 1 M queries with one line at the very end. Expect a few minutes for the pair on a
# server core; a busy laptop efficiency core took 11 minutes. The read driver is silent until it
# finishes; that is not a hang.
#
# Env:
#   COMPILER=gcc|clang   (default clang on macOS, gcc elsewhere)
#   EXP=EXP-NNN          (default EXP-000) — results land in experiments/<EXP>/bench-results/
#   TAG=...              optional label appended to the filename (e.g. BASELINE, machine id)
#   HDR_DIR=...          optional isolated C checkout (default workspace submodule)
#   BENCH_CPU=N          pin both drivers to logical CPU N with taskset (Linux)
#   WRITE_ITERATIONS=N   stop the write driver after N of its 100 iterations (default: all).
#                        For screening on a slow or shared machine; say so in the report.
#   BENCH_TIMING=1       append per-driver wall/user/sys seconds (drivers unchanged). If real is
#                        well above user+sys, the core was shared and the run is not usable.
set -euo pipefail

WORKSPACE="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_COMPILER=gcc
[[ "$(uname -s)" == "Darwin" ]] && DEFAULT_COMPILER=clang
COMPILER="${COMPILER:-$DEFAULT_COMPILER}"
EXP="${EXP:-EXP-000}"
TAG="${TAG:-}"
HDR_DIR="${HDR_DIR:-$WORKSPACE/HdrHistogram_c}"
BIN_DIR="$HDR_DIR/build/$COMPILER/test"
OUT_DIR="$WORKSPACE/experiments/$EXP/bench-results"
BENCH_CPU="${BENCH_CPU:-}"
WRITE_ITERATIONS="${WRITE_ITERATIONS:-0}"
# The read driver runs 3 warm-up + 20 timed runs of 1,000,000 queries (test/hdr_percentile_bench.c).
READ_QUERIES=23000000

[[ "$WRITE_ITERATIONS" =~ ^[0-9]+$ ]] || { echo "ERROR: WRITE_ITERATIONS must be a non-negative integer" >&2; exit 1; }

PIN=()
if [[ -n "$BENCH_CPU" ]]; then
  [[ "$BENCH_CPU" =~ ^[0-9]+$ ]] || { echo "ERROR: BENCH_CPU must be one logical CPU number" >&2; exit 1; }
  command -v taskset >/dev/null 2>&1 || { echo "ERROR: BENCH_CPU needs taskset (Linux util-linux)" >&2; exit 1; }
  PIN=(taskset -c "$BENCH_CPU")
fi
# Line-buffer the drivers' stdout so each iteration shows up as it finishes.
LINEBUF=()
command -v stdbuf >/dev/null 2>&1 && LINEBUF=(stdbuf -oL)

TS="$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT_DIR"

name="$TS-$COMPILER"
[[ -n "$TAG" ]] && name="$name-$TAG"
OUT="$OUT_DIR/$name.txt"
PIDFILE="$OUT_DIR/.$name.pid"
trap 'rm -f "$PIDFILE"' EXIT

now() { date +%s.%N 2>/dev/null | sed 's/N$/0/'; }


# Runs one driver, unmodified. Its PID goes to $PIDFILE (every wrapper execs, so it is the
# driver's own PID), which is how WRITE_ITERATIONS stops it.
run_driver() {
  local cmd=(bash -c 'echo $$ >"$0"; exec "$@"' "$PIDFILE" ${PIN[@]+"${PIN[@]}"} ${LINEBUF[@]+"${LINEBUF[@]}"} "$1")
  if [[ "${BENCH_TIMING:-0}" == 1 ]]; then
    local TIMEFORMAT="TIMING ${1##*/} real=%R user=%U sys=%S"
    { time "${cmd[@]}"; } 2>&1
  else
    "${cmd[@]}"
  fi
}

# Passes the write driver's lines through as they arrive, optionally stops it after N
# iterations, and prints the statistic to compare between runs: the median of the per-iteration
# ops/sec. The loop is in bash because some awks (mawk) block-buffer piped input.
summarise_write() {
  local line pid n=0 stopped=0 vals=""
  while IFS= read -r line; do
    if [[ "$line" == *"ops/sec:"* ]]; then
      (( stopped )) && continue
      printf '%s\n' "$line"
      line="${line##*: }"
      vals+="${line//,/}"$'\n'
      n=$((n + 1))
      if (( WRITE_ITERATIONS > 0 && n >= WRITE_ITERATIONS )); then
        pid="$(cat "$PIDFILE" 2>/dev/null || true)"
        if [[ "$pid" =~ ^[0-9]+$ ]]; then kill -INT "$pid" 2>/dev/null || true; fi
        stopped=1
      fi
    else
      printf '%s\n' "$line"
    fi
  done
  if (( n == 0 )); then
    echo "SUMMARY write: no iterations parsed"
    return 0
  fi
  printf '%s' "$vals" | awk '
    { n++; x[n] = $1 + 0 }
    END {
      for (i = 2; i <= n; i++) { k = x[i]; for (j = i - 1; j >= 1 && x[j] > k; j--) x[j + 1] = x[j]; x[j + 1] = k }
      for (i = 1; i <= n; i++) { s += x[i]; ss += x[i] * x[i] }
      mean = s / n; var = ss / n - mean * mean; if (var < 0) var = 0
      med = (n % 2) ? x[(n + 1) / 2] : (x[n / 2] + x[n / 2 + 1]) / 2
      printf "SUMMARY write: iterations=%d median=%.0f min=%.0f max=%.0f mean=%.0f cv=%.2f%% (ops/sec)\n", \
        n, med, x[1], x[n], mean, (mean > 0 ? 100 * sqrt(var) / mean : 0)
    }'
}

{
  echo "# HdrHistogram_c benchmark — $COMPILER — $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "# hdr commit: $(git -C "$HDR_DIR" rev-parse --short HEAD)"
  echo "# source status: $(git -C "$HDR_DIR" status --porcelain | wc -l | tr -d ' ') changed paths"
  echo "# host: $(uname -srm)"
  echo "# pinned cpu: ${BENCH_CPU:-none}"
  [[ "$WRITE_ITERATIONS" != 0 ]] && echo "# write driver stopped after $WRITE_ITERATIONS iterations (WRITE_ITERATIONS)"
  echo ""
  echo "## WRITE path — hdr_histogram_perf (hdr_record_value, ops/sec)"
  if [[ -x "$BIN_DIR/hdr_histogram_perf" ]]; then
    echo "==> write driver: 100 iterations, one line each" >&2
    # A driver stopped early by WRITE_ITERATIONS ends on SIGINT (130); that is expected.
    run_driver "$BIN_DIR/hdr_histogram_perf" | summarise_write || {
      status=$?
      [[ "$WRITE_ITERATIONS" != 0 && "$status" == 130 ]] || exit "$status"
    }
  else
    echo "(hdr_histogram_perf not built — run scripts/build-bench.sh)"
  fi
  echo ""
  echo "## READ path — hdr_percentile_bench (hdr_value_at_percentile)"
  if [[ -x "$BIN_DIR/hdr_percentile_bench" ]]; then
    echo "==> read driver: 23 runs of 1 M queries, silent until its single result line" >&2
    t0="$(now)"
    run_driver "$BIN_DIR/hdr_percentile_bench"
    t1="$(now)"
    # The driver prints two decimals of M queries/sec, which is too coarse below ~1 M/s.
    # This wall-clock figure covers the whole process: fill, 3 warm-up runs and 20 timed runs.
    awk -v a="$t0" -v b="$t1" -v q="$READ_QUERIES" 'BEGIN {
      d = b - a
      if (d > 0) printf "SUMMARY read: %d queries in %.3f s wall = %.1f K queries/sec (whole process, warm-up included)\n", q, d, q / d / 1000
    }'
  else
    echo "(hdr_percentile_bench not built — run scripts/build-bench.sh)"
  fi
} | tee "$OUT"

echo "==> Saved: $OUT" >&2
