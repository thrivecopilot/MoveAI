#!/usr/bin/env bash
# Runs the app's logic tests on Linux, without a Mac: scoring for every sport, saved sessions,
# trends and coaching words.
#
#   bash scripts/linux-tests/run.sh                         every test in tests.txt
#   bash scripts/linux-tests/run.sh RunningAnalysisTests    one class, or Class/testName
#
# Needs Python 3, and either Docker running or Linux with Swift 6. The first run takes a few minutes, later ones seconds.
#
# It compiles the app's own files (sources.txt) and tests (tests.txt) against small stand-ins
# for Apple's frameworks (stubs/). It does NOT build the app, open a video, find a body in a
# picture or draw a screen, so Swift changes still need a run in Xcode before they ship.
set -euo pipefail
H="$(cd "$(dirname "$0")" && pwd)"
P="${LINUX_TESTS_DIR:-${TMPDIR:-/tmp}/moveai-linux-tests}"
mkdir -p "$P"
python3 "$H/package.py" "$P"
ARGS=(test); [ $# -gt 0 ] && ARGS+=(--filter "$1")
LOG="$P/last.log"; STATUS=0
if [ "$(uname)" = Linux ] && command -v swift >/dev/null; then
  # The storage tests write to ~/Documents, so give them a home of their own.
  mkdir -p "$P/home/Documents"
  (cd "$P" && CFFIXED_USER_HOME="$P/home" MOVEAI_TEST_VIDEOS_DIR="$P/TestVideos" MOVEAI_POSE_CACHE_SUBDIR=cache_device swift "${ARGS[@]}") > "$LOG" 2>&1 || STATUS=$?
else
  docker run --rm -v "$P":/pkg -w /pkg -e MOVEAI_TEST_VIDEOS_DIR=/pkg/TestVideos -e MOVEAI_POSE_CACHE_SUBDIR=cache_device \
    swift:6.0-noble sh -c 'mkdir -p ~/Documents && exec swift "$@"' sh "${ARGS[@]}" > "$LOG" 2>&1 || STATUS=$?
fi
grep -E "error:|Test Case .*(failed|skipped)" "$LOG" | sort -u || true
SUMMARY="$(grep -E "Executed [0-9]+ tests?" "$LOG" | tail -1 || true)"
echo "${SUMMARY:-No tests ran.} Full log: $LOG"
if [ "$STATUS" -ne 0 ] || ! grep -qE "Executed [1-9][0-9]* tests?" <<<"$SUMMARY"; then echo "LINUX TESTS: FAIL"; exit 1; fi
echo "LINUX TESTS: PASS"
