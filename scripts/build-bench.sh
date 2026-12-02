#!/usr/bin/env bash
# Build HdrHistogram_c with the benchmark + perf targets wired in.
#
# Produces:
#   build/<compiler>/test/hdr_histogram_perf    — write-path (hdr_record_value) perf driver
#   build/<compiler>/test/hdr_percentile_bench   — read-path (hdr_value_at_percentile) microbench
#   build/<compiler>/test/hdr_histogram_benchmark — google-benchmark suite (non-Windows)
#
# Env:
#   COMPILER=gcc|clang   (default clang on macOS, gcc elsewhere)
#   BUILD_TYPE=...       (default RelWithDebInfo — keeps -g for perf annotate)
#   JOBS=...             (default online logical CPU count)
#   HDR_DIR=...          optional isolated C checkout (default workspace submodule), the same
#                        variable run-bench.sh and run-profile.sh take. Lets a baseline and a
#                        candidate be built side by side for interleaved runs.
set -euo pipefail

WORKSPACE="$(cd "$(dirname "$0")/.." && pwd)"
HDR_DIR="${HDR_DIR:-$WORKSPACE/HdrHistogram_c}"
DEFAULT_COMPILER=gcc
[[ "$(uname -s)" == "Darwin" ]] && DEFAULT_COMPILER=clang
COMPILER="${COMPILER:-$DEFAULT_COMPILER}"
BUILD_TYPE="${BUILD_TYPE:-RelWithDebInfo}"
BUILD_DIR="$HDR_DIR/build/$COMPILER"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)}"
CMAKE=cmake
if ! command -v "$CMAKE" >/dev/null 2>&1; then
  if [[ -x "$WORKSPACE/.tools/bin/cmake" ]]; then
    CMAKE="$WORKSPACE/.tools/bin/cmake"
  else
    echo "ERROR: cmake not found (install it or create .tools/bin/cmake)" >&2
    exit 1
  fi
fi

case "$COMPILER" in
  gcc)   CC=gcc;   CXX=g++ ;;
  clang) CC=clang; CXX=clang++ ;;
  *) echo "ERROR: unknown COMPILER=$COMPILER (gcc|clang)" >&2; exit 1 ;;
esac

echo "==> Configuring HdrHistogram_c ($COMPILER, $BUILD_TYPE)" >&2
"$CMAKE" -S "$HDR_DIR" -B "$BUILD_DIR" \
  -DCMAKE_C_COMPILER="$CC" \
  -DCMAKE_CXX_COMPILER="$CXX" \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DHDR_HISTOGRAM_BUILD_PROGRAMS=ON \
  -DHDR_HISTOGRAM_BUILD_BENCHMARK=ON \
  -DHDR_LOG_REQUIRED=ON \
  >/dev/null

echo "==> Building targets (programs + tests + bench drivers)" >&2
# Default target set includes the ctest binaries + hdr_histogram_perf + hdr_percentile_bench
"$CMAKE" --build "$BUILD_DIR" -j"$JOBS" >/dev/null
# google-benchmark suite is optional (downloads/builds a vendored zip); don't fail the run on it
"$CMAKE" --build "$BUILD_DIR" --target hdr_histogram_benchmark -j"$JOBS" >/dev/null 2>&1 || \
  echo "==> (hdr_histogram_benchmark skipped — google-benchmark unavailable)" >&2

echo "==> Built into $BUILD_DIR/test/" >&2
echo "==> Correctness gate, before any timing: ctest --test-dir $BUILD_DIR --output-on-failure" >&2
