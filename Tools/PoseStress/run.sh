#!/usr/bin/env bash
# Runs altered copies of the test clips through the app's own pose code, on this Mac.
#   bash Tools/PoseStress/run.sh [clip id ...]
# Everything it writes goes to a temp folder. It prints one line per altered copy.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; OUT="${OUT:-${TMPDIR:-/tmp}/posestress}"
SRC="$OUT/pkg/Sources/PoseStress"; mkdir -p "$SRC" "$OUT/results"
for f in Models/{AnalysisSummary,FeedbackMetricKind+MuayThai,FeedbackMetricKind+Running,Movement,MovementIssueKind+MuayThai,MovementIssueKind+Running,MovementRecording,MovementType,MuayThaiIssueCatalog,MuayThaiTechnique,PoseKeypoint,VideoAnalysis}.swift \
  Services/{AnalysisService,AnalysisSummaryBuilder,AnthropometryEstimator,FightStanceResolver,FormDeviationAnalyzer,KinematicAnalyzer,MuayThaiAnalyzer,MuayThaiAttemptRoleResolver,MuayThaiComboDetector,MuayThaiEventDetector,MuayThaiIssueDetectors,MuayThaiPunchHabits,MuayThaiScoring,MuayThaiStrikeFinder,MuayThaiTechniqueDetector,PoseBasedAnalysisService,PoseExtractor,PoseNormalizer,SquatAnalyzer,SquatMechanicsSolver,SquatRepFilter,VideoPoseReader}.swift \
  Utilities/{Log,MuayThaiDebug,PoseAnalysisHelpers,PoseTrack,SquatMechanicsConfig,SubjectTracker,VideoCaptureTips,VideoFrameReader,VideoFrameTimes,VideoProcessingHelpers}.swift; do
  sed '/^import UIKit$/d' "$ROOT/MoveAI/Core/$f" > "$SRC/$(basename "$f")"
done
cp "$ROOT/Tools/PoseStress/main.swift" "$SRC/main.swift"
cat > "$OUT/pkg/Package.swift" <<'P'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "PoseStress", platforms: [.macOS(.v14)], targets: [.executableTarget(name: "PoseStress", swiftSettings: [.unsafeFlags(["-suppress-warnings"])])])
P
swift build -c release --package-path "$OUT/pkg"
BIN="$(swift build -c release --package-path "$OUT/pkg" --show-bin-path)/PoseStress"
[ $# -gt 0 ] || set -- test_case_1 squat_side squat_front squat_diagonal jab_only cross_only
# Three at a time, so the Mac stays usable.
printf '%s\n' "$@" | xargs -P 3 -I{} sh -c '"$0" "$1" "$2" {} > "$2/{}.log" 2> "$2/{}.progress" || echo "FAILED {}: $(tail -3 "$2/{}.progress")"' "$BIN" "$ROOT/MoveAITests/TestVideos" "$OUT/results"
echo "RESULTS"; for id in "$@"; do cat "$OUT/results/$id.txt" 2>/dev/null || echo "== $id: no results"; echo; done
