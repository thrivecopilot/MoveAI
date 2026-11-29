#!/usr/bin/env bash
# Runs MoveAIUITests/AppStoreScreenshotTests and exports cleanly named Dark Mode
# App Store hero PNGs into .build/appstore-screenshots/.
#
# Usage:
#   scripts/export_appstore_screenshots.sh [--destination "platform=iOS Simulator,id=..."]

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT_DIR/MoveAI.xcodeproj"
SCHEME="MoveAI"
TEST_TARGET="MoveAIUITests/AppStoreScreenshotTests"
OUTPUT_DIR="$ROOT_DIR/.build/appstore-screenshots"
WORK_DIR="$ROOT_DIR/.build/appstore-screenshots-tmp"
RESULT_BUNDLE="$WORK_DIR/AppStoreScreenshots.xcresult"
RAW_EXPORT_DIR="$WORK_DIR/raw"

DESTINATION="${DESTINATION:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --destination)
      DESTINATION="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: export_appstore_screenshots.sh [--destination <xcodebuild-destination>]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: export_appstore_screenshots.sh [--destination <xcodebuild-destination>]" >&2
      exit 1
      ;;
  esac
done

log() {
  echo "[appstore-screenshots] $*"
}

err() {
  echo "[appstore-screenshots][error] $*" >&2
}

if ! command -v xcodebuild >/dev/null 2>&1 || ! command -v xcrun >/dev/null 2>&1; then
  err "xcodebuild and xcrun are required."
  exit 1
fi

if [[ -z "$DESTINATION" ]]; then
  for preferred in "iPhone 16 Pro Max" "iPhone 16 Pro" "iPhone 17 Pro" "iPhone 15 Pro"; do
    DEVICE_ID="$(xcrun simctl list devices available | sed -n "s/.*${preferred} (\\([A-F0-9-]*\\)).*/\\1/p" | head -n 1)"
    if [[ -n "$DEVICE_ID" ]]; then
      DESTINATION="platform=iOS Simulator,id=$DEVICE_ID"
      break
    fi
  done
fi

if [[ -z "$DESTINATION" ]]; then
  BOOTED_ID="$(xcrun simctl list devices booted | sed -n 's/.*(\([A-F0-9-]*\)) (Booted).*/\1/p' | head -n 1)"
  if [[ -n "$BOOTED_ID" ]]; then
    DESTINATION="platform=iOS Simulator,id=$BOOTED_ID"
  else
    ANY_ID="$(xcrun simctl list devices available | sed -n 's/.*iPhone.*(\([A-F0-9-]*\)).*/\1/p' | head -n 1)"
    if [[ -n "$ANY_ID" ]]; then
      DESTINATION="platform=iOS Simulator,id=$ANY_ID"
    else
      err "No available iPhone simulator found."
      exit 1
    fi
  fi
fi

rm -rf "$WORK_DIR"
mkdir -p "$OUTPUT_DIR" "$RAW_EXPORT_DIR"

SIM_UDID="$(echo "$DESTINATION" | sed -n 's/.*id=\([A-F0-9-]*\).*/\1/p')"
if [[ -n "$SIM_UDID" ]]; then
  xcrun simctl boot "$SIM_UDID" >/dev/null 2>&1 || true
  xcrun simctl privacy "$SIM_UDID" grant camera com.thrivecopilot.MoveAI >/dev/null 2>&1 || true
  xcrun simctl privacy "$SIM_UDID" grant photos com.thrivecopilot.MoveAI >/dev/null 2>&1 || true
fi

log "Destination: $DESTINATION"
log "Running $TEST_TARGET..."

export TEST_RUNNER_MOVEAI_KEEP_UI_SCREENSHOTS=1
xcodebuild test \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination "$DESTINATION" \
  -parallel-testing-enabled NO \
  -parallel-testing-worker-count 1 \
  "-only-testing:$TEST_TARGET" \
  -resultBundlePath "$RESULT_BUNDLE"

if [[ ! -d "$RESULT_BUNDLE" ]]; then
  err "Expected xcresult bundle not found at $RESULT_BUNDLE"
  exit 1
fi

log "Exporting attachments via xcresulttool..."
xcrun xcresulttool export attachments \
  --path "$RESULT_BUNDLE" \
  --output-path "$RAW_EXPORT_DIR"

python3 - "$RAW_EXPORT_DIR" "$OUTPUT_DIR" <<'PY'
import json
import os
import shutil
import sys

raw_dir = sys.argv[1]
out_dir = sys.argv[2]
manifest_path = os.path.join(raw_dir, "manifest.json")

known_names = [
    "01_Home",
    "02_VideoReview_Overview",
    "03_Trends_Insights",
    "04_MuayThai_Setup",
    "05_Profile_Telemetry",
]

exported = 0

if os.path.exists(manifest_path):
    with open(manifest_path, "r", encoding="utf-8") as fh:
        entries = json.load(fh)
    for test_entry in entries:
        for att in test_entry.get("attachments", []):
            src_name = att.get("exportedFileName", "")
            human_name = att.get("suggestedHumanReadableName", "")
            src_path = os.path.join(raw_dir, src_name)
            if not src_name or not os.path.isfile(src_path):
                continue

            target_stem = None
            for candidate in known_names:
                if candidate in human_name or candidate in src_name:
                    target_stem = candidate
                    break

            if target_stem is None:
                stem, _ = os.path.splitext(human_name or src_name)
                target_stem = stem

            _, ext = os.path.splitext(src_name)
            if not ext:
                ext = ".png"
            dst_path = os.path.join(out_dir, f"{target_stem}{ext}")
            shutil.copy2(src_path, dst_path)
            print(f"[appstore-screenshots] Saved {dst_path}")
            exported += 1
else:
    for filename in sorted(os.listdir(raw_dir)):
        if not filename.lower().endswith(".png"):
            continue
        src_path = os.path.join(raw_dir, filename)
        target_stem = None
        for candidate in known_names:
            if candidate in filename:
                target_stem = candidate
                break
        dst_name = f"{target_stem}.png" if target_stem else filename
        dst_path = os.path.join(out_dir, dst_name)
        shutil.copy2(src_path, dst_path)
        print(f"[appstore-screenshots] Saved {dst_path}")
        exported += 1

if exported == 0:
    print("[appstore-screenshots][error] No PNG attachments were exported.", file=sys.stderr)
    sys.exit(1)
PY

rm -rf "$WORK_DIR"
log "Done. App Store screenshots ready in $OUTPUT_DIR"
