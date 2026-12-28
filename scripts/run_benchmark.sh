#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$PROJECT_ROOT/MoveAI.xcodeproj"
SCHEME="MoveAI"

DEFAULT_DESTINATION="platform=iOS Simulator,id=B512B7D6-8471-4F50-98D4-EF0932937865"
DESTINATION="${MOVEAI_TEST_DESTINATION:-$DEFAULT_DESTINATION}"
DERIVED_DATA="${MOVEAI_BENCHMARK_DERIVED_DATA:-$PROJECT_ROOT/.build/benchmark-derived-data}"
BENCHMARKS_DIR="${MOVEAI_BENCHMARKS_DIR:-$PROJECT_ROOT/.build/benchmarks}"
OUTPUT_DIR="${MOVEAI_BENCHMARK_OUTPUT_DIR:-/tmp/moveai_benchmark_latest}"
POSE_CACHE_SUBDIR="${MOVEAI_POSE_CACHE_SUBDIR:-cache_device}"
TIMESTAMP="$(date -u +%Y%m%d_%H%M%S)"

mkdir -p "$BENCHMARKS_DIR"
rm -rf "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

SIGNING_ARGS=()
case "$DESTINATION" in
  *"Simulator"*)
    SIGNING_ARGS=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=)
    ;;
esac

# Pass environment variables to both iOS Simulator (TEST_RUNNER_*) and macOS test hosts.
export TEST_RUNNER_MOVEAI_BENCHMARK_OUTPUT_DIR="$OUTPUT_DIR"
export MOVEAI_BENCHMARK_OUTPUT_DIR="$OUTPUT_DIR"
export TEST_RUNNER_MOVEAI_POSE_CACHE_SUBDIR="$POSE_CACHE_SUBDIR"
export MOVEAI_POSE_CACHE_SUBDIR="$POSE_CACHE_SUBDIR"
export TEST_RUNNER_MOVEAI_ENABLE_MUAY_THAI_ANALYZER=1
export MOVEAI_ENABLE_MUAY_THAI_ANALYZER=1
export TEST_RUNNER_MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER=1
export MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER=1

if [ -n "${MOVEAI_STRICT_STRIKE_COUNTS:-}" ]; then
  export TEST_RUNNER_MOVEAI_STRICT_STRIKE_COUNTS="$MOVEAI_STRICT_STRIKE_COUNTS"
fi
if [ -n "${MOVEAI_FIXTURE_IDS:-}" ]; then
  export TEST_RUNNER_MOVEAI_FIXTURE_IDS="$MOVEAI_FIXTURE_IDS"
fi

echo "[benchmark] running MultiSportBenchmarkTests"
echo "[benchmark] destination: $DESTINATION"
echo "[benchmark] derivedData: $DERIVED_DATA"
echo "[benchmark] pose cache:  $POSE_CACHE_SUBDIR"
echo "[benchmark] output dir:  $OUTPUT_DIR"

set +e
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" \
xcodebuild test \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED_DATA" \
  -parallel-testing-enabled NO \
  -maximum-concurrent-test-simulator-destinations 1 \
  -maximum-concurrent-test-device-destinations 1 \
  -only-testing:MoveAITests/MultiSportBenchmarkTests \
  "${SIGNING_ARGS[@]}"
XCODE_STATUS=$?
set -e

JSON_SRC="$OUTPUT_DIR/scorecard.json"
MD_SRC="$OUTPUT_DIR/scorecard.md"
JSON_ARCHIVE="$BENCHMARKS_DIR/scorecard_${TIMESTAMP}.json"
MD_ARCHIVE="$BENCHMARKS_DIR/scorecard_${TIMESTAMP}.md"

if [ -f "$JSON_SRC" ]; then
  cp "$JSON_SRC" "$JSON_ARCHIVE"
  cp "$JSON_SRC" "$BENCHMARKS_DIR/latest.json"
  echo "[benchmark] saved JSON scorecard: $JSON_ARCHIVE"
else
  echo "[benchmark] warning: JSON scorecard not found at $JSON_SRC" >&2
fi

if [ -f "$MD_SRC" ]; then
  cp "$MD_SRC" "$MD_ARCHIVE"
  cp "$MD_SRC" "$BENCHMARKS_DIR/latest.md"
  echo "[benchmark] saved Markdown scorecard: $MD_ARCHIVE"
  echo ""
  cat "$MD_SRC"
else
  echo "[benchmark] warning: Markdown scorecard not found at $MD_SRC" >&2
fi

exit "$XCODE_STATUS"
