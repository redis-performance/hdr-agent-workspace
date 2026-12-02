#!/usr/bin/env bash
# Profile the HdrHistogram_c hot path with perf (Linux) or sample (macOS).
#
# Defaults to the WRITE-path driver (hdr_histogram_perf). Set DRIVER=read to
# profile the percentile (read) path instead.
#
# Env:
#   COMPILER=gcc|clang   (default clang on macOS, gcc elsewhere)
#   EXP=EXP-NNN          (default EXP-000)
#   DRIVER=write|read    (default write)
#   HDR_DIR=...         optional isolated C checkout
#   PROFILE_OUT_DIR=... optional output directory (keep raw machine identifiers local)
#   PERF_BIN=...        optional Linux perf executable
#   PROFILE_SECONDS=... optional positive integer sampling duration per Linux run
#   BENCH_CPU=N         pin the profiled driver to logical CPU N with taskset (Linux)
#   PERF_CALLGRAPH=...  perf --call-graph mode (default dwarf,16384, as in docs/PYROSCOPE.md;
#                       use fp for a build with -fno-omit-frame-pointer, lbr on Intel)
#   PERF_SUDO=1         run perf through sudo. Off by default: perf works unprivileged when
#                       kernel.perf_event_paranoid is 2 or lower.
#
# Set PROFILE_SECONDS (8 is enough). Without it the driver runs to completion (100 s to several
# minutes), and a dwarf call-graph capture of that is several GB.
# If perf is not permitted on this machine the script stops and says what to record instead
# (docs/PARTICIPANTS.md); it never changes a system setting.
set -euo pipefail

WORKSPACE="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_COMPILER=gcc
[[ "$(uname -s)" == "Darwin" ]] && DEFAULT_COMPILER=clang
COMPILER="${COMPILER:-$DEFAULT_COMPILER}"
EXP="${EXP:-EXP-000}"
DRIVER="${DRIVER:-write}"
HDR_DIR="${HDR_DIR:-$WORKSPACE/HdrHistogram_c}"
PERF_BIN="${PERF_BIN:-perf}"
PERF_CALLGRAPH="${PERF_CALLGRAPH:-dwarf,16384}"
BENCH_CPU="${BENCH_CPU:-}"
BIN_DIR="$HDR_DIR/build/$COMPILER/test"
OUT_DIR="${PROFILE_OUT_DIR:-$WORKSPACE/experiments/$EXP/profile-results}"
TS="$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT_DIR"

case "$DRIVER" in
  write) BIN="$BIN_DIR/hdr_histogram_perf" ;;
  read)  BIN="$BIN_DIR/hdr_percentile_bench" ;;
  *) echo "ERROR: DRIVER must be write|read" >&2; exit 1 ;;
esac

if [[ ! -x "$BIN" ]]; then
  echo "ERROR: $BIN not built — run scripts/build-bench.sh" >&2
  exit 1
fi

DATA="$OUT_DIR/$TS-$COMPILER-$DRIVER.data"
REPORT="$OUT_DIR/$TS-$COMPILER-$DRIVER.txt"

if [[ "$(uname -s)" == "Darwin" ]]; then
  echo "==> sample ($DRIVER path, $COMPILER; 10 seconds at 1 ms)" >&2
  "$BIN" >/dev/null 2>&1 &
  PID=$!
  if ! sample "$PID" 10 1 -file "$REPORT" >/dev/null 2>&1; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    echo "ERROR: sample failed" >&2
    exit 1
  fi
  wait "$PID"
  echo "==> Saved: $REPORT" >&2
  exit 0
fi

# --- Linux: perf ---------------------------------------------------------------------------
PIN=()
if [[ -n "$BENCH_CPU" ]]; then
  [[ "$BENCH_CPU" =~ ^[0-9]+$ ]] || { echo "ERROR: BENCH_CPU must be one logical CPU number" >&2; exit 1; }
  PIN=(taskset -c "$BENCH_CPU")
fi
PERF=("$PERF_BIN")
if [[ "${PERF_SUDO:-0}" == 1 ]]; then
  PERF=(sudo "$PERF_BIN")
else
  command -v "$PERF_BIN" >/dev/null 2>&1 || {
    echo "ERROR: $PERF_BIN not found. Install perf for the running kernel, or record the profile as" >&2
    echo "       unavailable with this reason (docs/PARTICIPANTS.md, 'When perf is not permitted')." >&2
    exit 1
  }
  PARANOID="$(cat /proc/sys/kernel/perf_event_paranoid 2>/dev/null || echo unknown)"
  if [[ "$PARANOID" =~ ^-?[0-9]+$ ]] && (( PARANOID > 2 )); then
    echo "ERROR: kernel.perf_event_paranoid=$PARANOID: unprivileged perf is not permitted on this machine." >&2
    echo "       With root: sudo sysctl kernel.perf_event_paranoid=1   (a system setting; yours to decide)" >&2
    echo "       Without root: do not work around it. Record the profile and the TMA tree as unavailable," >&2
    echo "       with this value as the reason: docs/PARTICIPANTS.md, 'When perf is not permitted'." >&2
    exit 3
  fi
fi
# User-space cycles with full call stacks, the same capture docs/PYROSCOPE.md pushes.
RECORD=(record -e cycles:u -F 999 --call-graph "$PERF_CALLGRAPH")
SCRIPT_TXT="$OUT_DIR/$TS-$COMPILER-$DRIVER.script"

if [[ -n "${PROFILE_SECONDS:-}" ]]; then
  [[ "$PROFILE_SECONDS" =~ ^[1-9][0-9]*$ ]] || {
    echo "ERROR: PROFILE_SECONDS must be a positive integer" >&2
    exit 1
  }
  bounded_perf() {
    local status=0
    "${PERF[@]}" "$@" -- ${PIN[@]+"${PIN[@]}"} timeout -s INT "$PROFILE_SECONDS" "$BIN" || status=$?
    [[ "$status" == 0 || "$status" == 124 ]]
  }
  bounded_perf "${RECORD[@]}" -o "$DATA" >/dev/null 2>"$OUT_DIR/$TS-$COMPILER-$DRIVER.perf-record.err" || {
    echo "ERROR: bounded perf record failed:" >&2
    tail -5 "$OUT_DIR/$TS-$COMPILER-$DRIVER.perf-record.err" >&2
    exit 1
  }
  "${PERF[@]}" script -i "$DATA" >"$SCRIPT_TXT" 2>/dev/null || true
  STAT="$OUT_DIR/$TS-$COMPILER-$DRIVER-stat.txt"
  bounded_perf stat -e branches,branch-misses,cache-references,cache-misses,instructions,cycles \
    >"$STAT" 2>&1 || {
      echo "ERROR: bounded perf stat failed" >&2
      exit 1
    }
  {
    echo "# Bounded perf report — $DRIVER path — $COMPILER"
    echo "# hdr commit: $(git -C "$HDR_DIR" rev-parse HEAD)"
    echo "# Each profile/counter run is externally limited to $PROFILE_SECONDS seconds."
    echo "# capture: ${RECORD[*]}; pinned cpu: ${BENCH_CPU:-none}"
    echo "## Top symbols"
    "${PERF[@]}" report -i "$DATA" --stdio --no-children 2>/dev/null | awk '/^[[:space:]]+[0-9]/ { if (++n <= 25) print }'
    echo "## Counter sample"
    cat "$STAT"
  } | tee "$REPORT"
  echo "==> Saved: $REPORT" >&2
  echo "==> perf script text for scripts/pyroscope.py: $SCRIPT_TXT" >&2
  exit 0
fi

echo "==> perf record ($DRIVER path, $COMPILER)" >&2
echo "==> the driver runs to completion and the capture can reach several GB; PROFILE_SECONDS=8 bounds it" >&2
"${PERF[@]}" "${RECORD[@]}" -o "$DATA" -- ${PIN[@]+"${PIN[@]}"} "$BIN" >/dev/null 2>"$OUT_DIR/$TS-$COMPILER-$DRIVER.perf-record.err" || {
  echo "ERROR: perf record failed:" >&2
  tail -5 "$OUT_DIR/$TS-$COMPILER-$DRIVER.perf-record.err" >&2
  exit 1
}
"${PERF[@]}" script -i "$DATA" >"$SCRIPT_TXT" 2>/dev/null || true

{
  echo "# perf report — $DRIVER path — $COMPILER — $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "# hdr commit: $(git -C "$HDR_DIR" rev-parse --short HEAD)"
  echo "# capture: ${RECORD[*]}; pinned cpu: ${BENCH_CPU:-none}"
  echo ""
  echo "## Top symbols"
  "${PERF[@]}" report -i "$DATA" --stdio --no-children 2>/dev/null | awk '/^[[:space:]]+[0-9]/ { if (++n <= 25) print }'
  echo ""
  echo "## perf stat (IPC, branch + cache miss rates)"
  "${PERF[@]}" stat -e branches,branch-misses,cache-references,cache-misses,instructions,cycles \
    -- ${PIN[@]+"${PIN[@]}"} "$BIN" 2>&1 | tail -20
} | tee "$REPORT"

echo "==> Saved: $REPORT" >&2
echo "==> perf script text for scripts/pyroscope.py: $SCRIPT_TXT" >&2
