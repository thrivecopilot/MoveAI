# Current Task

## Plan
- [ ] Item 1
- [ ] Item 2

## Backlog / TODO
- [x] **Video width**: Fixed via Option B — `VideoReviewLayoutView` now gives the video surface an explicit `DeviceInfo.screenWidth` frame (the failed `.ignoresSafeArea(edges: .horizontal)` attempts were removed). Guarded by `assertVideoSurfaceFullBleed()` probe assertions in `StructuralUITests` (medium/collapsed/expanded). Verified on simulator; needs a quick on-device spot check.

## Verify Plan
_Check in before starting_

## Progress
_Mark complete as you go_

## Review

### Production-readiness pass (2026-06-10)

**Data integrity**
- Imported videos now move from `tmp/` into Documents (`VideoStorage.importToPermanentStorage`) before a session references them.
- Sessions persist `videoFileName` instead of absolute container URLs (`Session`/`SessionMetadata` custom Codable); legacy absolute URLs migrate by resolving the file name against the current container.
- Deleting a session (or Delete Account) removes its video and pose sidecar; shared videos are reference-checked.
- Pose data moved to `Documents/Sessions/Poses/<id>.json` sidecars (backup-excluded, regenerable). Sessions load without pose data at launch; `SessionManager.hydratedSession`/`currentSession(for:)` hydrate on demand with a small cache. Legacy inline files split on first load.

**App Review / App Store**
- `PrivacyInfo.xcprivacy` added (UserDefaults CA92.1, no tracking, no collected data).
- Removed unused `NSHealthClinicalHealthRecordsShareUsageDescription` and `NSUserTrackingUsageDescription`.
- App icon installed from `logo.png` (the with-wordmark version, resampled to 1024², opaque). `logo_no_text.png` is also at the repo root but is not installed.
- Deployment target lowered 18.5 → 18.0.
- Sign in with Apple: credential revocation handled (launch check + notification); Profile gained Sign Out and Delete Account & Data (confirmation → wipe sessions/videos/health defaults/keychain).

**Stability / performance**
- KVO status observer replaced with auto-invalidating block observation.
- Free-running 0.1s UI timer replaced with `AVPlayer.addPeriodicTimeObserver` (token + end-of-playback observer removed in deinit).
- MetricKit crash/hang diagnostics (`CrashReportManager`) persists payloads to Application Support/Diagnostics (last 20).
- Core-service logging on `os.Logger` (`Log.storage/video/analysis/auth`); storage failures surface via alert in Session History.
- Dead code removed: `MockAnalysisService`, `LiveAnalysisService`, `PoseOverlayViewCALayer`.

**Tests**: `SessionStorageTests` (14) + `AuthLifecycleTests` (5) cover portability, migration, sidecars, deletion, keychain lifecycle, account wipe.

**Units fix (follow-up)**: profile height/weight storage is canonically metric (cm/kg) with all display formatting centralized in `ProfileUnits` (`Core/Utilities/ProfileUnits.swift`). Fixed: ProfileView formatted cm as inches ("14'9\""), the HealthKit import wrote inches/lbs into the metric keys, and PersonalInfoStepView's edit round-trip truncated an inch off the stored height. Covered by `ProfileUnitsTests` (12 tests).

### Muay Thai pass (2026-06-11)

**Test infrastructure**: the cache-backed regression failed 4/4 on a timestamp-based staleness guard although every video's SHA256 still matched its cache `.meta.json`. `MuayThaiLabeledFixtureRunner` now trusts the content hash when the mtime looks stale. Run with `bash scripts/muay-thai-regression.sh analyze cache_device` (the committed cache dir has no leading dot).

**Usability**
- Technique picker rebuilt on CoachTheme: flat list with category captions, per-technique badge (`Full analysis` for the fixture-validated jab/cross/roundhouse, `Early checks` for the rest, via `MuayThaiTechnique.analysisDepth`), stance explainer, Continue button names the choice. "Movement" renamed "Footwork".
- `MuayThaiSelectionMemory`: first launch defaults to Auto Detect; afterwards the picker restores the last mode, technique and stance.
- Recovery from a failed or wrong auto-detect: the analysis-error state offers Choose Technique, and the Overview shows the detected technique with a Change action; both re-run analysis on the existing pose data.
- Technique-aware filming tips in the camera overlay and the upload sheet (`MuayThaiTechnique.captureTip`).
- New `MuayThai_techniqueSelection` scenario in ScenarioRouter, wired into `ScreenshotTests` and `StructuralUITests`.

**Tests**: `MuayThaiSelectionTests` (memory round trip, cold-start default, corrupt values, badges, tips).

**Cleanup pass (2026-11-27)**:
- Replaced the 0.15s chained-sheet timer in `MovementSelectionView` with a single `.sheet(item:onDismiss:)` handoff, and moved `MovementMasteryHomeView`'s Muay Thai confirmation dialog presentation into `onDismiss`.
- Removed the duplicate `"Muay Thai"` / `"Running"` single-card section headers in `MovementSelectionView` (grouped under `"Sports"`).
- Fixed Light Mode invisible white icons in `MainTabView`'s `CustomTabBar`.
- Shared `MainTabView`'s `SessionManager` into `MovementMasteryHomeView` and `TrendsView`'s `MovementSelectionView` so new sessions sync immediately across Home, Profile, and Trends.
- Replaced production `print()` calls outside the cross-platform squat analyzers with `os.Logger` (`CameraCaptureView`, `HealthManager`, `KeychainHelper`, `AnalysisResultsView`, `VideoPlayerView`, `VideoProcessingHelpers`, `PoseAnalysisService`).
- Added `MuayThai_techniqueSelection` to `ScreenshotTests` and `StructuralUITests`.

**Signing (resolved 2026-11-27)**: Running on physical iPhone works again.

### UI Modernization & Launch Polish Pass (2026-11-29, branch `ui-modernization`)

**Dark Athletic Aesthetic (WHOOP × Strava) & Navigation**
- Rebuilt visual language on `CoachTheme` + `CoachPrimitives` (deep obsidian canvas `#0A0C10`, matte carbon cards `#15181F`, `1px` hairlines, tabular rounded telemetry typography, electric cyan / Strava orange / semantic green-amber-red accents, dark-default with full adaptive Light Mode support).
- Streamlined shell to 4-tab dock (`Train · Sessions · Trends · Profile`), upgraded action-first Home (`Form Telemetry` ring + 1-tap Record/Upload cards for Squat, Muay Thai, and Running + inline Muay Thai Configure pill), pro Camera HUD, Upload Import, Onboarding (`Welcome`, `Sign In`, `Apple Health`, `Athlete Biometrics`), and Profile (`Edit Profile` sheet, Apple Health sync, App Version).
- Added 1-tap native Share Card (`SessionShareCardView` + `ActivityShareSheet` for iMessage/WhatsApp/X/IG) and destructive `Delete Session` actions with confirmation in both `VideoReviewLayoutView` and `SessionHistoryView`.
- Reordered `SessionHistoryView` filter pills so active movements (`Squat`, `Muay Thai`, `Running`) appear immediately in the viewport.

**Telemetry, Scoring & Coaching Insightfulness**
- Fixed front-view squat rep summary parity: wired `judgeDepth` into `AnalysisSummaryBuilder`, matched `SquatAnalyzer`'s `first(where: \.isAtDepth)` depth rule, counted non-depth actionable rep warnings in `unitsNeedingAttention`, added legacy reconciliation in `AnalysisSummaryBuilder.buildLegacy`, and persisted `cameraAngle` on `AnalysisResult` so expanded Overview surfaces a `Front View Analysis` telemetry callout.
- Wired `valgusReps` from bottom/early-ascent detection in `SquatAnalyzer` into `calculateOverallScore` without false-positive penalties on standing frames.
- Fixed Running attempt summaries to return `nil` when only `.runningCaptureQualityLimited` is present, and excluded non-actionable capture/coverage warnings from `TrendsInsightsEngine`.
- Made `Trends` movement-aware across Squat, Muay Thai, and Running: tailored `Today's Cue` copy, full Muay Thai & Running coaching metadata in `TrendsMappings`, curated Muay Thai & Running expert catalogs in `TrendsExpertCatalog`, clean issue titles without movement prefixes, and clean empty state when 0 sessions exist (no synthetic 100/100 bars).
- Upgraded `OverviewTabView`, `IssueSummaryTabView`, `NotesTabView`, `CueOverlayView`, and `DraggableAnalysisSheet` (WHOOP-style score ring + tier badge, Clean Execution card, adaptive Light/Dark sheet surface, monospaced timestamp pills, haptics, and fixed container accessibility modifier ordering).

**Verification**
- Device build (`generic/platform=iOS`), full `MoveAITests` (236+ unit tests including 29/29 `MultiSportBenchmarkTests`, 11/11 `AthleteMemoryEngineTests`, 16/16 `ShareVideoExporterTests`, 0 failures), Muay Thai cache regression (4/4), UI/structural/accessibility/screenshot tests (`MoveAIUITests`, `StructuralUITests`, `StructuredUITests`, `ScreenshotTests`, `AppStoreScreenshotTests`), and visual screenshot audit across Dark & Light modes.

**Compounding Systems & Bug Fixes Added (2026-11-29, branch `ui-modernization`)**
- Fixed `CoachScreenContainer` / `VideoImportView` vertical cropping during upload processing (`VideoImport_processing` scenario + `testVideoImportProcessing_fillsFullScreenWidthWithoutCropping`).
- Enabled diagonal squat checks by default (`SquatAnalyzer.isDiagonalChecksEnabled`, `canJudgeDepth` single source of truth), filtered non-actionable coverage notices out of `Top Fixes` into `cameraCoverageSection`, and fixed non-depth rep warning score parity.
- Fixed Muay Thai post-gate `attemptsWithIssues` count in `MuayThaiIssueDetectors` (caught by the new Multi-Sport Benchmark) and deferred `CameraService` permission prompting until `CameraCaptureView` appears.
- **Multi-Sport Benchmark & Overnight Tuning Harness**: `MoveAITests/MultiSportBenchmarkTests.swift`, `scripts/run_benchmark.sh`, `docs/testing/multi-sport-benchmark.md` (29/29 cases passing across Squat, Muay Thai, and Running with JSON + Markdown scorecards).
- **Compounding Athlete Memory v1**: `AthleteMemory.swift`, `AthleteMemoryEngine.swift`, `Athlete Memory` card in `TrendsView` (Personal Baseline, Best vs. Latest delta, closed-loop Cue Effectiveness with automatic alternate cue rotation), and `vs. Personal Best` strip in expanded `OverviewTabView`.
- **Distribution & Ship-in-Public Engine**: `ShareVideoExporter.swift` (on-device `AVMutableComposition` + synchronized electric-cyan pose skeleton + score HUD `.mp4` exporter), upgraded `SessionShareCardView`, `"Share Highlight Video"` in `VideoReviewLayoutView`, plus `AppStoreScreenshotTests.swift` + `scripts/export_appstore_screenshots.sh`.

**Still open before launch**: decide between the with-wordmark icon (installed) and `logo_no_text.png`; localization decision; remote crash reporting backend (MetricKit payloads are local-only); web-analyzer P0.5 kinematics gap (tracked in `MOVEAI_WEB_TODO.md` + parity harness known-differences); on-device iPhone smoke test of `ui-modernization` before merging to `main`.
