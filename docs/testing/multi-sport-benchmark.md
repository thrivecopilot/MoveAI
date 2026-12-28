# Multi-Sport Benchmark & Overnight Tuning Harness

The MoveAI multi-sport benchmark suite (`MoveAITests/MultiSportBenchmarkTests.swift`) evaluates **Squat**, **Muay Thai**, and **Running** in one fast, deterministic pass (using cached/synthetic poses with no live video decoding) and writes a structured scorecard for overnight tuning diffs.

## Quick Start

Run the full multi-sport benchmark with one command:

```bash
./scripts/run_benchmark.sh
```

What it does:
1. Targets the booted iPhone 16 Pro simulator (`B512B7D6-8471-4F50-98D4-EF0932937865`) by default.
2. Uses isolated derived data at `.build/benchmark-derived-data`.
3. Executes `MoveAITests/MultiSportBenchmarkTests` with `TEST_RUNNER_MOVEAI_BENCHMARK_OUTPUT_DIR` set.
4. Archives timestamped scorecards to `.build/benchmarks/scorecard_<timestamp>.{json,md}` (and updates `.build/benchmarks/latest.{json,md}`).
5. Prints the Markdown scorecard to stdout.

### Useful Environment Overrides

| Variable | Default | Purpose |
| --- | --- | --- |
| `MOVEAI_TEST_DESTINATION` | `platform=iOS Simulator,id=B512B7D6-8471-4F50-98D4-EF0932937865` | Override target simulator or macOS destination |
| `MOVEAI_POSE_CACHE_SUBDIR` | `cache_device` | Select which Muay Thai pose cache directory under `MoveAITests/TestVideos/` to use |
| `MOVEAI_BENCHMARK_OUTPUT_DIR` | `/tmp/moveai_benchmark_latest` | Working directory where the test runner writes `scorecard.json` and `scorecard.md` |
| `MOVEAI_STRICT_STRIKE_COUNTS` | unset (`0`) | Set to `1` to fail Muay Thai cases when strike count differs from manifest `expectedStrikeCount` |
| `MOVEAI_FIXTURE_IDS` | unset | Comma-separated subset of Muay Thai fixture IDs to evaluate |

## Reading the Scorecard

Each run produces two synchronized files:
- **`scorecard_<timestamp>.md`**: Human-readable summary table across Squat, Muay Thai, and Running, plus per-fixture metrics and a `## Failures` list when any invariant breaks.
- **`scorecard_<timestamp>.json`**: Deterministic, sorted-key JSON (`schemaVersion: 1`) intended for automated diffing between overnight runs:

```bash
diff -u .build/benchmarks/scorecard_20261129_010000.json .build/benchmarks/scorecard_20261129_040000.json
```

### Invariants Enforced

- **Squat** (`web_pose_fixtures`: `front_squat_side`, `front_squat_front`, `front_squat_diagonal`, `not_a_squat_kick`, `not_a_squat_jab`):
  - Exact rep counts (`3` full reps on valid views; rejection on non-squat clips).
  - Exact camera angle classification (`.side`, `.front`, `.diagonal`) and `depthJudged` parity (`true`, `false`, `true`).
  - Zero `.squatCameraAngleLimited` warnings on valid views and zero `.squatDepthTooShallow` when `depthJudged == false`.
  - **Score-to-summary invariant**: never `score >= 99.5` while `unitsNeedingAttention > 0`, and never `unitsNeedingAttention > 0` without actionable form feedback.
- **Muay Thai** (cached device fixtures via `MuayThaiLabeledFixtureRunner`, skipped gracefully if cache is absent):
  - Strike summary parity (`totalUnits == goodUnits + unitsNeedingAttention` and `warningEvents == actionableWarnings.count`).
  - **Zero capture-quality penalty regressions**: score must equal `MuayThaiScoring.score` computed over actionable warnings only (capture-quality and coverage notes never deduct points).
  - Auto-detected technique accuracy and manifest `requiredIssueKinds` / `forbiddenIssueKinds`.
- **Running** (deterministic synthetic gait scenarios):
  - `running_clean_form` -> score `100`, zero warnings, `.good` feedback, valid `.attempt` summary.
  - `running_low_cadence` -> `.runningLowCadence` with `.runningCadenceSpm < 158`.
  - `running_excessive_forward_lean` -> `.runningExcessiveForwardLean` with `.runningTorsoLeanDegrees > 20`.
  - `running_overstriding` -> `.runningOverstriding` with `.runningOverstrideRatio > 1.45`.
  - `running_capture_quality_limited` -> `.runningCaptureQualityLimited`, fallback score `62.0`, and `analysisSummary == nil`.

## Adding Real-World iPhone Clips as Ground-Truth Cases

### Adding a Squat Clip
1. Export the clip's normalized pose JSON (`width`, `height`, `frames: [{t, k}]`) into `MoveAITests/TestVideos/web_pose_fixtures/<clip_id>.json` (keep the source `.mov` alongside under `MoveAITests/TestVideos/front_squat/` if stored locally).
2. Add a `SquatFixtureExpectation` entry to `MultiSportBenchmarkTests.squatExpectations` specifying `expectedValidSquat`, `expectedReps`, `expectedCameraAngle`, and `expectedDepthJudged`.
3. Re-run `./scripts/run_benchmark.sh` and confirm the new row appears in the Squat scorecard table with `PASS`.

### Adding a Muay Thai Clip
1. Place the iPhone `.mov` clip in `MoveAITests/TestVideos/`.
2. Add a fixture entry to `MoveAITests/TestVideos/muay_thai_labeled_fixtures.json` with `id`, `videoFile`, `analysisMode`, stance/technique labels, `expectedStrikeCount`, and `requiredIssueKinds` / `forbiddenIssueKinds`.
3. Extract pose cache on device (preferred) or macOS Vision:
   ```bash
   ./scripts/muay-thai-regression.sh extract-device <device_udid> cache_device
   # or for fast local iteration:
   ./scripts/muay-thai-regression.sh extract cache_device
   ```
4. Re-run `./scripts/run_benchmark.sh` — `MultiSportBenchmarkTests` automatically picks up every cached entry in `muay_thai_labeled_fixtures.json`.

### Adding a Running Case
- For deterministic biomechanical threshold tests, append a `RunningScenario` in `MultiSportBenchmarkTests.testRunningBenchmark()` with the target gait parameters and metric assertions.
- For real iPhone running videos, add the clip + cache entry to `MoveAITests/TestVideos/running_labeled_fixtures.json` and run `./scripts/running-regression.sh analyze` alongside `./scripts/run_benchmark.sh`.
