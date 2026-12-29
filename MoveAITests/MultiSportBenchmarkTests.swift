import XCTest
import CoreGraphics
@testable import MoveAI

/// Unified multi-sport benchmark suite covering Squat, Muay Thai, and Running.
///
/// Designed to be fast and deterministic (cached/synthetic poses only, no live video decoding)
/// and to emit a machine-readable `BenchmarkScorecard` (JSON + Markdown) for overnight tuning
/// and regression diffing.
@MainActor
final class MultiSportBenchmarkTests: XCTestCase {

    // MARK: - Scorecard Schema

    struct BenchmarkScorecard: Codable {
        let schemaVersion: Int
        let generatedAt: String
        let overallPassed: Bool
        let totalCases: Int
        let passedCases: Int
        let failedCases: Int
        let skippedSports: [String]
        let squat: SquatBenchmarkSection?
        let muayThai: MuayThaiBenchmarkSection?
        let running: RunningBenchmarkSection?
    }

    struct SquatBenchmarkSection: Codable {
        let status: String
        let passedCases: Int
        let totalCases: Int
        let cases: [SquatCaseRecord]
    }

    struct SquatCaseRecord: Codable {
        let id: String
        let expectedValidSquat: Bool
        let passed: Bool
        let expectedReps: Int?
        let actualReps: Int
        let fullReps: Int
        let expectedCameraAngle: String?
        let actualCameraAngle: String?
        let expectedDepthJudged: Bool?
        let actualDepthJudged: Bool?
        let score: Double?
        let totalUnits: Int?
        let goodUnits: Int?
        let unitsNeedingAttention: Int?
        let warningEvents: Int?
        let issueKinds: [String]
        let failureReasons: [String]
    }

    struct MuayThaiBenchmarkSection: Codable {
        let status: String
        let cacheSubdir: String
        let passedCases: Int
        let totalCases: Int
        let autoDetectMatched: Int
        let autoDetectTotal: Int
        let exactStrikeMatches: Int
        let strikeExpectationsTotal: Int
        let averageScore: Double?
        let cases: [MuayThaiCaseRecord]
    }

    struct MuayThaiCaseRecord: Codable {
        let id: String
        let analysisMode: String
        let passed: Bool
        let expectedTechnique: String?
        let detectedTechnique: String?
        let detectionConfidence: Double?
        let expectedStrikes: Int?
        let actualStrikes: Int
        let goodUnits: Int
        let unitsNeedingAttention: Int
        let warningEvents: Int
        let score: Double
        let hasCaptureQualityWarning: Bool
        let issueKinds: [String]
        let failureReasons: [String]
    }

    struct RunningBenchmarkSection: Codable {
        let status: String
        let passedCases: Int
        let totalCases: Int
        let cases: [RunningCaseRecord]
    }

    struct RunningCaseRecord: Codable {
        let id: String
        let passed: Bool
        let score: Double
        let hasSummary: Bool
        let totalUnits: Int?
        let goodUnits: Int?
        let unitsNeedingAttention: Int?
        let warningEvents: Int?
        let issueKinds: [String]
        let metrics: [String: Double]
        let failureReasons: [String]
    }

    // MARK: - Shared Run State

    private static var squatReport: SquatBenchmarkSection?
    private static var muayThaiReport: MuayThaiBenchmarkSection?
    private static var runningReport: RunningBenchmarkSection?

    private static let defaultOutputDirectory = "/tmp/moveai_benchmark_latest"
    private static let outputDirectoryEnvKey = "MOVEAI_BENCHMARK_OUTPUT_DIR"

    // MARK: - Web Pose Fixture Loader (Squat)

    private struct WebPoseFixture: Decodable {
        struct Frame: Decodable {
            let t: Double
            let k: [String: [Double]]
        }

        let width: Double
        let height: Double
        let frames: [Frame]
    }

    private struct SquatFixtureExpectation {
        let name: String
        let expectedValidSquat: Bool
        let expectedReps: Int?
        let expectedCameraAngle: CameraAngle?
        let expectedDepthJudged: Bool?
    }

    /// Vision reports these joints only (no heels or toes).
    private static let visionJoints: Set<String> = [
        "nose", "leftEye", "rightEye", "leftEar", "rightEar", "neck",
        "leftShoulder", "rightShoulder", "leftElbow", "rightElbow", "leftWrist", "rightWrist",
        "leftHip", "rightHip", "root", "leftKnee", "rightKnee", "leftAnkle", "rightAnkle"
    ]

    private static let squatExpectations: [SquatFixtureExpectation] = [
        SquatFixtureExpectation(
            name: "front_squat_side",
            expectedValidSquat: true,
            expectedReps: 3,
            expectedCameraAngle: .side,
            expectedDepthJudged: true
        ),
        SquatFixtureExpectation(
            name: "front_squat_front",
            expectedValidSquat: true,
            expectedReps: 3,
            expectedCameraAngle: .front,
            expectedDepthJudged: false
        ),
        SquatFixtureExpectation(
            name: "front_squat_diagonal",
            expectedValidSquat: true,
            expectedReps: 3,
            expectedCameraAngle: .diagonal,
            expectedDepthJudged: true
        ),
        SquatFixtureExpectation(
            name: "not_a_squat_kick",
            expectedValidSquat: false,
            expectedReps: nil,
            expectedCameraAngle: nil,
            expectedDepthJudged: nil
        ),
        SquatFixtureExpectation(
            name: "not_a_squat_jab",
            expectedValidSquat: false,
            expectedReps: nil,
            expectedCameraAngle: nil,
            expectedDepthJudged: nil
        ),
    ]

    // MARK: - Squat Benchmark

    func testSquatBenchmark() throws {
        let fixturesDir = MuayThaiLabeledFixtureRunner.testVideosDirectory()
            .appendingPathComponent("web_pose_fixtures", isDirectory: true)
        guard FileManager.default.fileExists(atPath: fixturesDir.path) else {
            Self.squatReport = SquatBenchmarkSection(
                status: "skipped",
                passedCases: 0,
                totalCases: 0,
                cases: []
            )
            Self.persistScorecard()
            throw XCTSkip("Missing web_pose_fixtures directory at \(fixturesDir.path)")
        }

        var records: [SquatCaseRecord] = []
        var allFailures: [String] = []

        for expectation in Self.squatExpectations {
            let loaded = try loadWebPoseFixture(named: expectation.name, in: fixturesDir)
            let analysis = SquatAnalyzer.analyzeFullSequence(loaded.poses, videoAspect: loaded.aspect)
            var reasons: [String] = []

            if expectation.expectedValidSquat {
                switch analysis {
                case .failure(let error):
                    reasons.append("expected valid squat but failed: \(error.primaryMessage)")
                    records.append(
                        SquatCaseRecord(
                            id: expectation.name,
                            expectedValidSquat: true,
                            passed: false,
                            expectedReps: expectation.expectedReps,
                            actualReps: 0,
                            fullReps: 0,
                            expectedCameraAngle: expectation.expectedCameraAngle?.rawValue,
                            actualCameraAngle: nil,
                            expectedDepthJudged: expectation.expectedDepthJudged,
                            actualDepthJudged: nil,
                            score: nil,
                            totalUnits: nil,
                            goodUnits: nil,
                            unitsNeedingAttention: nil,
                            warningEvents: nil,
                            issueKinds: [],
                            failureReasons: reasons
                        )
                    )

                case .success(let result):
                    let fullReps = result.reps.filter(\.isFullRep).count
                    let issueKinds = Array(Set(result.feedback.compactMap { $0.issueKind?.rawValue })).sorted()
                    let summary = AnalysisSummaryBuilder.build(
                        movementType: .squat,
                        feedback: result.feedback,
                        reps: result.reps,
                        depthMetrics: result.depthMetrics,
                        judgeDepth: result.depthJudged
                    )

                    if let expectedReps = expectation.expectedReps {
                        if result.reps.count != expectedReps {
                            reasons.append("expected \(expectedReps) reps, got \(result.reps.count)")
                        }
                        if fullReps != expectedReps {
                            reasons.append("expected \(expectedReps) full reps, got \(fullReps)")
                        }
                    }

                    if let expectedAngle = expectation.expectedCameraAngle, result.cameraAngle != expectedAngle {
                        reasons.append("expected cameraAngle=\(expectedAngle.rawValue), got \(result.cameraAngle?.rawValue ?? "nil")")
                    }

                    if let expectedDepthJudged = expectation.expectedDepthJudged, result.depthJudged != expectedDepthJudged {
                        reasons.append("expected depthJudged=\(expectedDepthJudged), got \(result.depthJudged)")
                    }

                    if !result.depthJudged, result.feedback.contains(where: { $0.issueKind == .squatDepthTooShallow }) {
                        reasons.append("emitted squat.depth_too_shallow even though depthJudged == false")
                    }

                    if result.feedback.contains(where: { $0.issueKind == .squatCameraAngleLimited }) {
                        reasons.append("valid squat view emitted squat.camera_angle_limited")
                    }

                    if !(0.0...100.0).contains(result.overallScore) {
                        reasons.append("score out of range: \(result.overallScore)")
                    }

                    if let summary {
                        if summary.unitKind != .rep {
                            reasons.append("expected rep summary unitKind, got \(summary.unitKind.rawValue)")
                        }
                        if summary.totalUnits != result.reps.count {
                            reasons.append("summary totalUnits (\(summary.totalUnits)) != reps.count (\(result.reps.count))")
                        }
                        if summary.goodUnits + summary.unitsNeedingAttention != summary.checkedUnits {
                            reasons.append("summary parity violated: good(\(summary.goodUnits)) + attn(\(summary.unitsNeedingAttention)) != total(\(summary.totalUnits))")
                        }
                        // Score-to-summary invariant #1: never Score == 100 with unitsNeedingAttention > 0
                        if result.overallScore >= 99.5 && summary.unitsNeedingAttention > 0 {
                            reasons.append("score-to-summary invariant violated: score=\(formatNumber(result.overallScore)) while unitsNeedingAttention=\(summary.unitsNeedingAttention)")
                        }
                        // Score-to-summary invariant #2: never unitsNeedingAttention > 0 without actionable form feedback
                        let actionableWarnings = result.feedback.filter {
                            ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .squatCameraAngleLimited
                        }
                        if summary.unitsNeedingAttention > 0 && actionableWarnings.isEmpty {
                            reasons.append("score-to-summary invariant violated: unitsNeedingAttention=\(summary.unitsNeedingAttention) with zero actionable form feedback")
                        }
                    } else {
                        reasons.append("expected non-nil AnalysisSummary for valid squat reps")
                    }

                    records.append(
                        SquatCaseRecord(
                            id: expectation.name,
                            expectedValidSquat: true,
                            passed: reasons.isEmpty,
                            expectedReps: expectation.expectedReps,
                            actualReps: result.reps.count,
                            fullReps: fullReps,
                            expectedCameraAngle: expectation.expectedCameraAngle?.rawValue,
                            actualCameraAngle: result.cameraAngle?.rawValue,
                            expectedDepthJudged: expectation.expectedDepthJudged,
                            actualDepthJudged: result.depthJudged,
                            score: round2(result.overallScore),
                            totalUnits: summary?.totalUnits,
                            goodUnits: summary?.goodUnits,
                            unitsNeedingAttention: summary?.unitsNeedingAttention,
                            warningEvents: summary?.warningEvents,
                            issueKinds: issueKinds,
                            failureReasons: reasons
                        )
                    )
                }
            } else {
                switch analysis {
                case .failure:
                    records.append(
                        SquatCaseRecord(
                            id: expectation.name,
                            expectedValidSquat: false,
                            passed: true,
                            expectedReps: 0,
                            actualReps: 0,
                            fullReps: 0,
                            expectedCameraAngle: nil,
                            actualCameraAngle: nil,
                            expectedDepthJudged: nil,
                            actualDepthJudged: nil,
                            score: nil,
                            totalUnits: nil,
                            goodUnits: nil,
                            unitsNeedingAttention: nil,
                            warningEvents: nil,
                            issueKinds: [],
                            failureReasons: []
                        )
                    )
                case .success(let result):
                    reasons.append("non-squat clip falsely counted \(result.reps.count) squat rep(s)")
                    records.append(
                        SquatCaseRecord(
                            id: expectation.name,
                            expectedValidSquat: false,
                            passed: false,
                            expectedReps: 0,
                            actualReps: result.reps.count,
                            fullReps: result.reps.filter(\.isFullRep).count,
                            expectedCameraAngle: nil,
                            actualCameraAngle: result.cameraAngle?.rawValue,
                            expectedDepthJudged: nil,
                            actualDepthJudged: result.depthJudged,
                            score: round2(result.overallScore),
                            totalUnits: nil,
                            goodUnits: nil,
                            unitsNeedingAttention: nil,
                            warningEvents: nil,
                            issueKinds: Array(Set(result.feedback.compactMap { $0.issueKind?.rawValue })).sorted(),
                            failureReasons: reasons
                        )
                    )
                }
            }

            if !reasons.isEmpty {
                allFailures.append("\(expectation.name): \(reasons.joined(separator: "; "))")
            }
        }

        let passedCount = records.filter(\.passed).count
        Self.squatReport = SquatBenchmarkSection(
            status: allFailures.isEmpty ? "passed" : "failed",
            passedCases: passedCount,
            totalCases: records.count,
            cases: records
        )
        Self.persistScorecard()

        XCTAssertTrue(allFailures.isEmpty, "Squat benchmark regressions:\n\(allFailures.joined(separator: "\n"))")
    }

    // MARK: - Muay Thai Benchmark

    func testMuayThaiBenchmark() async throws {
        let savedEnv = captureEnv([
            "MOVEAI_ENABLE_MUAY_THAI_ANALYZER",
            "MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER",
            "MOVEAI_POSE_CACHE_SUBDIR"
        ])
        defer { restoreEnv(savedEnv) }

        setenv("MOVEAI_ENABLE_MUAY_THAI_ANALYZER", "1", 1)
        setenv("MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER", "1", 1)

        let resolvedCacheSubdir = configureMuayThaiCacheSubdirIfNeeded()
        let enforceStrictStrikeCounts = ProcessInfo.processInfo.environment["MOVEAI_STRICT_STRIKE_COUNTS"] == "1"

        let fixtures: [MuayThaiLabeledFixtureRunner.Fixture]
        do {
            fixtures = try MuayThaiLabeledFixtureRunner.loadFixtures().sorted { $0.id < $1.id }
        } catch {
            Self.muayThaiReport = MuayThaiBenchmarkSection(
                status: "skipped",
                cacheSubdir: resolvedCacheSubdir,
                passedCases: 0,
                totalCases: 0,
                autoDetectMatched: 0,
                autoDetectTotal: 0,
                exactStrikeMatches: 0,
                strikeExpectationsTotal: 0,
                averageScore: nil,
                cases: []
            )
            Self.persistScorecard()
            throw XCTSkip("Muay Thai fixture manifest unavailable: \(error.localizedDescription)")
        }

        let cachedFixtures = fixtures.filter { MuayThaiLabeledFixtureRunner.cacheExists(for: $0) }
        guard !cachedFixtures.isEmpty else {
            Self.muayThaiReport = MuayThaiBenchmarkSection(
                status: "skipped",
                cacheSubdir: resolvedCacheSubdir,
                passedCases: 0,
                totalCases: 0,
                autoDetectMatched: 0,
                autoDetectTotal: 0,
                exactStrikeMatches: 0,
                strikeExpectationsTotal: 0,
                averageScore: nil,
                cases: []
            )
            Self.persistScorecard()
            throw XCTSkip("Muay Thai pose cache missing (cacheSubdir=\(resolvedCacheSubdir)). Refresh cache or set MOVEAI_POSE_CACHE_SUBDIR=cache_device.")
        }

        var records: [MuayThaiCaseRecord] = []
        var allFailures: [String] = []
        var autoDetectMatched = 0
        var autoDetectTotal = 0
        var exactStrikeMatches = 0
        var strikeExpectationsTotal = 0
        var scoreSum = 0.0

        for fixture in cachedFixtures {
            let poseData: [PoseDetectionResult]
            do {
                poseData = try await MuayThaiLabeledFixtureRunner.loadOrExtractPoseData(for: fixture)
            } catch MuayThaiLabeledFixtureRunner.RunnerError.cacheUnavailable(_, let reason) {
                if records.isEmpty && cachedFixtures.count == 1 {
                    Self.muayThaiReport = MuayThaiBenchmarkSection(
                        status: "skipped",
                        cacheSubdir: resolvedCacheSubdir,
                        passedCases: 0,
                        totalCases: 0,
                        autoDetectMatched: 0,
                        autoDetectTotal: 0,
                        exactStrikeMatches: 0,
                        strikeExpectationsTotal: 0,
                        averageScore: nil,
                        cases: []
                    )
                    Self.persistScorecard()
                    throw XCTSkip("Muay Thai cache unavailable for \(fixture.id): \(reason)")
                }
                let failure = "cache unavailable: \(reason)"
                allFailures.append("\(fixture.id): \(failure)")
                records.append(
                    MuayThaiCaseRecord(
                        id: fixture.id,
                        analysisMode: fixture.analysisMode.rawValue,
                        passed: false,
                        expectedTechnique: fixture.expectedDetectedTechnique?.rawValue ?? fixture.selectedTechnique?.rawValue,
                        detectedTechnique: nil,
                        detectionConfidence: nil,
                        expectedStrikes: fixture.expectedStrikeCount,
                        actualStrikes: 0,
                        goodUnits: 0,
                        unitsNeedingAttention: 0,
                        warningEvents: 0,
                        score: 0,
                        hasCaptureQualityWarning: false,
                        issueKinds: [],
                        failureReasons: [failure]
                    )
                )
                continue
            }

            let result = try await MuayThaiLabeledFixtureRunner.analyzeFixture(fixture, poseData: poseData)
            var reasons: [String] = []
            scoreSum += result.score

            let issueKinds = Array(MuayThaiLabeledFixtureRunner.issueKindSet(from: result)).sorted()
            let hasCaptureQualityWarning = result.feedback.contains {
                $0.issueKind == .muayThaiCaptureQualityLimited || $0.issueKind == .muayThaiAnalysisCoverageLimited
            }
            let actionableWarnings = result.feedback.filter {
                ($0.severity == .warning || $0.severity == .critical)
                    && $0.issueKind != .muayThaiCaptureQualityLimited
                    && $0.issueKind != .muayThaiAnalysisCoverageLimited
            }

            if !(0.0...100.0).contains(result.score) {
                reasons.append("score out of range: \(result.score)")
            }

            let actualStrikes = result.analysisSummary?.totalUnits ?? 0
            let goodUnits = result.analysisSummary?.goodUnits ?? 0
            let unitsNeedingAttention = result.analysisSummary?.unitsNeedingAttention ?? 0
            let warningEvents = result.analysisSummary?.warningEvents ?? 0

            if let summary = result.analysisSummary {
                if summary.unitKind != .strike {
                    reasons.append("expected strike summary unitKind, got \(summary.unitKind.rawValue)")
                }
                if summary.goodUnits + summary.unitsNeedingAttention != summary.checkedUnits {
                    reasons.append("summary parity violated: good(\(summary.goodUnits)) + attn(\(summary.unitsNeedingAttention)) != total(\(summary.totalUnits))")
                }
                if summary.warningEvents != actionableWarnings.count {
                    reasons.append("warningEvents (\(summary.warningEvents)) != actionableWarnings (\(actionableWarnings.count))")
                }
                if result.score >= 99.5 && summary.unitsNeedingAttention > 0 {
                    reasons.append("score-to-summary invariant violated: score=\(formatNumber(result.score)) while unitsNeedingAttention=\(summary.unitsNeedingAttention)")
                }
            } else {
                reasons.append("expected non-nil AnalysisSummary for Muay Thai fixture")
            }

            // Zero capture-quality penalty regression: score must match scoring over actionable feedback only.
            let expectedScoreWithoutCapturePenalty = MuayThaiScoring.score(
                feedback: actionableWarnings,
                attemptsCount: actualStrikes
            )
            if abs(result.score - expectedScoreWithoutCapturePenalty) > 0.01 {
                reasons.append(
                    "capture-quality penalty regression: score=\(formatNumber(result.score)) != expectedWithoutCapturePenalty=\(formatNumber(expectedScoreWithoutCapturePenalty))"
                )
            }
            if actionableWarnings.isEmpty && result.score < 99.99 {
                reasons.append("score penalized (\(formatNumber(result.score))) despite zero actionable warnings")
            }

            // Auto-detect technique accuracy
            if fixture.analysisMode == .autoDetect, let expectedTech = fixture.expectedDetectedTechnique {
                autoDetectTotal += 1
                if result.detectedTechnique == expectedTech {
                    autoDetectMatched += 1
                } else {
                    reasons.append("expected detectedTechnique=\(expectedTech.rawValue), got \(result.detectedTechnique?.rawValue ?? "nil")")
                }
            }

            // Manifest issue expectations
            let issueSet = Set(issueKinds)
            for required in fixture.requiredIssueKinds where !issueSet.contains(required) {
                reasons.append("missing required issue \(required)")
            }
            for forbidden in fixture.forbiddenIssueKinds where issueSet.contains(forbidden) {
                reasons.append("found forbidden issue \(forbidden)")
            }

            // Strike count tracking (and optional strict enforcement)
            if let expectedStrikes = fixture.expectedStrikeCount {
                strikeExpectationsTotal += 1
                if actualStrikes == expectedStrikes {
                    exactStrikeMatches += 1
                } else if enforceStrictStrikeCounts {
                    reasons.append("expected \(expectedStrikes) strikes, got \(actualStrikes)")
                }
                if expectedStrikes > 0 && actualStrikes == 0 {
                    reasons.append("expected >0 strikes (manifest=\(expectedStrikes)), got 0")
                }
            }

            let reportedTechnique = result.detectedTechnique?.rawValue ?? fixture.selectedTechnique?.rawValue
            let expectedTechniqueLabel = fixture.expectedDetectedTechnique?.rawValue ?? fixture.selectedTechnique?.rawValue

            records.append(
                MuayThaiCaseRecord(
                    id: fixture.id,
                    analysisMode: fixture.analysisMode.rawValue,
                    passed: reasons.isEmpty,
                    expectedTechnique: expectedTechniqueLabel,
                    detectedTechnique: reportedTechnique,
                    detectionConfidence: result.detectionConfidence.map(round3),
                    expectedStrikes: fixture.expectedStrikeCount,
                    actualStrikes: actualStrikes,
                    goodUnits: goodUnits,
                    unitsNeedingAttention: unitsNeedingAttention,
                    warningEvents: warningEvents,
                    score: round2(result.score),
                    hasCaptureQualityWarning: hasCaptureQualityWarning,
                    issueKinds: issueKinds,
                    failureReasons: reasons
                )
            )

            if !reasons.isEmpty {
                allFailures.append("\(fixture.id): \(reasons.joined(separator: "; "))")
            }
        }

        let passedCount = records.filter(\.passed).count
        let averageScore = records.isEmpty ? nil : round2(scoreSum / Double(records.count))
        Self.muayThaiReport = MuayThaiBenchmarkSection(
            status: allFailures.isEmpty ? "passed" : "failed",
            cacheSubdir: resolvedCacheSubdir,
            passedCases: passedCount,
            totalCases: records.count,
            autoDetectMatched: autoDetectMatched,
            autoDetectTotal: autoDetectTotal,
            exactStrikeMatches: exactStrikeMatches,
            strikeExpectationsTotal: strikeExpectationsTotal,
            averageScore: averageScore,
            cases: records
        )
        Self.persistScorecard()

        XCTAssertTrue(allFailures.isEmpty, "Muay Thai benchmark regressions:\n\(allFailures.joined(separator: "\n"))")
    }

    // MARK: - Running Benchmark

    func testRunningBenchmark() async throws {
        let service = PoseBasedAnalysisService()
        var records: [RunningCaseRecord] = []
        var allFailures: [String] = []

        struct RunningScenario {
            let id: String
            let poses: [PoseDetectionResult]
            let duration: TimeInterval
            let expectedIssue: MovementIssueKind?
            let expectedMetricKind: FeedbackMetricKind?
            let validate: (AnalysisResult, inout [String]) -> Void
        }

        let scenarios: [RunningScenario] = [
            RunningScenario(
                id: "running_clean_form",
                poses: makeSyntheticRunningPoses(
                    frameCount: 120,
                    strideFrequencyHz: 1.50,
                    torsoLeanDegrees: 8.0,
                    ankleSwingAmplitude: 0.10,
                    hipBounceAmplitude: 0.01
                ),
                duration: 4.0,
                expectedIssue: nil,
                expectedMetricKind: nil,
                validate: { result, reasons in
                    if abs(result.score - 100.0) > 0.01 {
                        reasons.append("expected score 100.0 for clean form, got \(Self.formatNumber(result.score))")
                    }
                    let warnings = result.feedback.filter { $0.severity == .warning || $0.severity == .critical }
                    if !warnings.isEmpty {
                        let kinds = warnings.compactMap { $0.issueKind?.rawValue }.joined(separator: ",")
                        reasons.append("expected zero warnings for clean form, got [\(kinds)]")
                    }
                    if !result.feedback.contains(where: { $0.severity == .good }) {
                        reasons.append("expected .good feedback item for clean running form")
                    }
                    if let summary = result.analysisSummary {
                        if summary.unitKind != .attempt {
                            reasons.append("expected attempt summary unitKind, got \(summary.unitKind.rawValue)")
                        }
                        if summary.unitsNeedingAttention != 0 {
                            reasons.append("expected 0 unitsNeedingAttention, got \(summary.unitsNeedingAttention)")
                        }
                        if summary.goodUnits != summary.totalUnits {
                            reasons.append("expected all units good (\(summary.goodUnits)/\(summary.totalUnits))")
                        }
                    } else {
                        reasons.append("expected non-nil analysisSummary for clean running clip")
                    }
                }
            ),
            RunningScenario(
                id: "running_low_cadence",
                poses: makeSyntheticRunningPoses(
                    frameCount: 120,
                    strideFrequencyHz: 1.00,
                    torsoLeanDegrees: 8.0,
                    ankleSwingAmplitude: 0.10,
                    hipBounceAmplitude: 0.01
                ),
                duration: 4.0,
                expectedIssue: .runningLowCadence,
                expectedMetricKind: .runningCadenceSpm,
                validate: { result, reasons in
                    let matching = result.feedback.first { $0.issueKind == .runningLowCadence }
                    if matching == nil {
                        reasons.append("missing running.cadence.low warning")
                    }
                    if let cadence = matching?.metrics?.first(where: { $0.kind == .runningCadenceSpm })?.value {
                        if cadence >= 158.0 {
                            reasons.append("expected cadence < 158 spm, got \(Self.formatNumber(cadence))")
                        }
                    } else {
                        reasons.append("missing running.cadence_spm metric")
                    }
                    let unexpectedWarnings = result.feedback.filter {
                        ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .runningLowCadence
                    }
                    if !unexpectedWarnings.isEmpty {
                        reasons.append("unexpected extra warnings: \(unexpectedWarnings.compactMap { $0.issueKind?.rawValue })")
                    }
                    if result.score >= 99.5 {
                        reasons.append("expected score < 100 for low cadence, got \(Self.formatNumber(result.score))")
                    }
                }
            ),
            RunningScenario(
                id: "running_excessive_forward_lean",
                poses: makeSyntheticRunningPoses(
                    frameCount: 120,
                    strideFrequencyHz: 1.50,
                    torsoLeanDegrees: 28.0,
                    ankleSwingAmplitude: 0.10,
                    hipBounceAmplitude: 0.01
                ),
                duration: 4.0,
                expectedIssue: .runningExcessiveForwardLean,
                expectedMetricKind: .runningTorsoLeanDegrees,
                validate: { result, reasons in
                    let matching = result.feedback.first { $0.issueKind == .runningExcessiveForwardLean }
                    if matching == nil {
                        reasons.append("missing running.posture.excessive_forward_lean warning")
                    }
                    if let lean = matching?.metrics?.first(where: { $0.kind == .runningTorsoLeanDegrees })?.value {
                        if lean <= 20.0 {
                            reasons.append("expected torso lean > 20°, got \(Self.formatNumber(lean))°")
                        }
                    } else {
                        reasons.append("missing running.torso_lean_degrees metric")
                    }
                    let unexpectedWarnings = result.feedback.filter {
                        ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .runningExcessiveForwardLean
                    }
                    if !unexpectedWarnings.isEmpty {
                        reasons.append("unexpected extra warnings: \(unexpectedWarnings.compactMap { $0.issueKind?.rawValue })")
                    }
                    if result.score >= 99.5 {
                        reasons.append("expected score < 100 for excessive forward lean, got \(Self.formatNumber(result.score))")
                    }
                }
            ),
            RunningScenario(
                id: "running_overstriding",
                poses: makeSyntheticRunningPoses(
                    frameCount: 120,
                    strideFrequencyHz: 1.50,
                    torsoLeanDegrees: 8.0,
                    ankleSwingAmplitude: 0.25,
                    hipBounceAmplitude: 0.01
                ),
                duration: 4.0,
                expectedIssue: .runningOverstriding,
                expectedMetricKind: .runningOverstrideRatio,
                validate: { result, reasons in
                    let matching = result.feedback.first { $0.issueKind == .runningOverstriding }
                    if matching == nil {
                        reasons.append("missing running.stride.overstriding warning")
                    }
                    if let overstride = matching?.metrics?.first(where: { $0.kind == .runningOverstrideRatio })?.value {
                        if overstride <= 1.45 {
                            reasons.append("expected overstride ratio > 1.45, got \(Self.formatNumber(overstride))")
                        }
                    } else {
                        reasons.append("missing running.overstride_ratio metric")
                    }
                    let unexpectedWarnings = result.feedback.filter {
                        ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .runningOverstriding
                    }
                    if !unexpectedWarnings.isEmpty {
                        reasons.append("unexpected extra warnings: \(unexpectedWarnings.compactMap { $0.issueKind?.rawValue })")
                    }
                    if result.score >= 99.5 {
                        reasons.append("expected score < 100 for overstriding, got \(Self.formatNumber(result.score))")
                    }
                }
            ),
            RunningScenario(
                id: "running_capture_quality_limited",
                poses: (0..<24).map { frame in
                    PoseDetectionResult(
                        keypoints: [],
                        frameIndex: frame,
                        timestamp: Date(timeIntervalSince1970: Double(frame) / 30.0)
                    )
                },
                duration: 0.8,
                expectedIssue: .runningCaptureQualityLimited,
                expectedMetricKind: nil,
                validate: { result, reasons in
                    if !result.feedback.contains(where: { $0.issueKind == .runningCaptureQualityLimited }) {
                        reasons.append("missing running.capture_quality_limited warning")
                    }
                    if result.analysisSummary != nil {
                        reasons.append("expected analysisSummary == nil for capture-quality-limited running clip")
                    }
                    if abs(result.score - 62.0) > 0.01 {
                        reasons.append("expected capture-quality fallback score 62.0, got \(Self.formatNumber(result.score))")
                    }
                }
            ),
        ]

        for scenario in scenarios {
            let recording = MovementRecording(
                movementType: .running,
                videoURL: URL(fileURLWithPath: "/tmp/\(scenario.id).mov"),
                duration: scenario.duration,
                poseData: scenario.poses
            )
            let result = try await service.analyzeMovement(recording)
            var reasons: [String] = []

            if !(0.0...100.0).contains(result.score) {
                reasons.append("score out of range: \(result.score)")
            }

            scenario.validate(result, &reasons)

            // Shared score-to-summary invariant whenever summary is present
            if let summary = result.analysisSummary {
                if summary.goodUnits + summary.unitsNeedingAttention != summary.checkedUnits {
                    reasons.append("summary parity violated: good(\(summary.goodUnits)) + attn(\(summary.unitsNeedingAttention)) != total(\(summary.totalUnits))")
                }
                if result.score >= 99.5 && summary.unitsNeedingAttention > 0 {
                    reasons.append("score-to-summary invariant violated: score=\(formatNumber(result.score)) while unitsNeedingAttention=\(summary.unitsNeedingAttention)")
                }
                let actionableWarnings = result.feedback.filter {
                    ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .runningCaptureQualityLimited
                }
                if summary.unitsNeedingAttention > 0 && actionableWarnings.isEmpty {
                    reasons.append("score-to-summary invariant violated: unitsNeedingAttention=\(summary.unitsNeedingAttention) without actionable feedback")
                }
            }

            let issueKinds = Array(Set(result.feedback.compactMap { $0.issueKind?.rawValue })).sorted()
            var metricsMap: [String: Double] = [:]
            for item in result.feedback {
                for metric in item.metrics ?? [] {
                    metricsMap[metric.kind.rawValue] = round3(metric.value)
                }
            }

            records.append(
                RunningCaseRecord(
                    id: scenario.id,
                    passed: reasons.isEmpty,
                    score: round2(result.score),
                    hasSummary: result.analysisSummary != nil,
                    totalUnits: result.analysisSummary?.totalUnits,
                    goodUnits: result.analysisSummary?.goodUnits,
                    unitsNeedingAttention: result.analysisSummary?.unitsNeedingAttention,
                    warningEvents: result.analysisSummary?.warningEvents,
                    issueKinds: issueKinds,
                    metrics: metricsMap,
                    failureReasons: reasons
                )
            )

            if !reasons.isEmpty {
                allFailures.append("\(scenario.id): \(reasons.joined(separator: "; "))")
            }
        }

        let passedCount = records.filter(\.passed).count
        Self.runningReport = RunningBenchmarkSection(
            status: allFailures.isEmpty ? "passed" : "failed",
            passedCases: passedCount,
            totalCases: records.count,
            cases: records
        )
        Self.persistScorecard()

        XCTAssertTrue(allFailures.isEmpty, "Running benchmark regressions:\n\(allFailures.joined(separator: "\n"))")
    }

    // MARK: - Helpers

    private func loadWebPoseFixture(named name: String, in directory: URL) throws -> (poses: [PoseDetectionResult], aspect: Double) {
        let url = directory.appendingPathComponent("\(name).json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Missing web pose fixture at \(url.path)")
        }

        let fixture = try JSONDecoder().decode(WebPoseFixture.self, from: Data(contentsOf: url))
        let poses: [PoseDetectionResult] = fixture.frames.map { frame in
            let timestamp = Date(timeIntervalSince1970: frame.t / 1000.0)
            let keypoints = frame.k.compactMap { jointName, values -> PoseKeypoint? in
                guard Self.visionJoints.contains(jointName), values.count == 3, values[2] > 0.1 else {
                    return nil
                }
                return PoseKeypoint(
                    name: jointName,
                    position: CGPoint(x: values[0], y: values[1]),
                    confidence: Float(values[2]),
                    timestamp: timestamp
                )
            }
            let frameIndex = Int((frame.t / 1000.0 * 30.0).rounded())
            return PoseDetectionResult(keypoints: keypoints, frameIndex: frameIndex, timestamp: timestamp)
        }
        return (poses, fixture.width / fixture.height)
    }

    private func makeSyntheticRunningPoses(
        frameCount: Int,
        strideFrequencyHz: Double,
        torsoLeanDegrees: Double,
        ankleSwingAmplitude: Double,
        hipBounceAmplitude: Double
    ) -> [PoseDetectionResult] {
        let fps = 30.0
        let torsoHeight = 0.20
        let leanOffsetX = torsoHeight * tan(torsoLeanDegrees * .pi / 180.0)

        return (0..<frameCount).map { frame in
            let timeSeconds = Double(frame) / fps
            let phase = (2.0 * .pi * strideFrequencyHz * timeSeconds) + 0.15
            let swing = ankleSwingAmplitude * sin(phase)
            let bounce = hipBounceAmplitude * sin(2.0 * phase)

            let hipY = 0.54 + bounce
            let shoulderY = hipY + torsoHeight
            let noseY = shoulderY + 0.12
            let kneeY = 0.38
            let ankleY = 0.22

            let leftAnkleX = 0.50 + swing
            let rightAnkleX = 0.50 - swing

            let timestamp = Date(timeIntervalSince1970: timeSeconds)
            let keypoints: [PoseKeypoint] = [
                makeKeypoint(.nose, x: 0.50 + leanOffsetX, y: noseY, timestamp: timestamp),
                makeKeypoint(.leftShoulder, x: 0.46 + leanOffsetX, y: shoulderY, timestamp: timestamp),
                makeKeypoint(.rightShoulder, x: 0.54 + leanOffsetX, y: shoulderY, timestamp: timestamp),
                makeKeypoint(.leftHip, x: 0.47, y: hipY, timestamp: timestamp),
                makeKeypoint(.rightHip, x: 0.53, y: hipY, timestamp: timestamp),
                makeKeypoint(.leftKnee, x: 0.47, y: kneeY, timestamp: timestamp),
                makeKeypoint(.rightKnee, x: 0.53, y: kneeY, timestamp: timestamp),
                makeKeypoint(.leftAnkle, x: leftAnkleX, y: ankleY, timestamp: timestamp),
                makeKeypoint(.rightAnkle, x: rightAnkleX, y: ankleY, timestamp: timestamp),
                makeKeypoint(.root, x: 0.50, y: hipY - 0.02, timestamp: timestamp),
            ]

            return PoseDetectionResult(keypoints: keypoints, frameIndex: frame, timestamp: timestamp)
        }
    }

    private func makeKeypoint(_ joint: BodyJoint, x: Double, y: Double, timestamp: Date) -> PoseKeypoint {
        PoseKeypoint(
            name: joint.rawValue,
            position: CGPoint(x: x, y: y),
            confidence: 1.0,
            timestamp: timestamp
        )
    }

    private func configureMuayThaiCacheSubdirIfNeeded() -> String {
        let env = ProcessInfo.processInfo.environment
        if let explicitDir = env["MOVEAI_POSE_CACHE_DIR"], !explicitDir.isEmpty {
            return explicitDir
        }
        if let explicitSubdir = env["MOVEAI_POSE_CACHE_SUBDIR"], !explicitSubdir.isEmpty {
            return explicitSubdir
        }

        let committedCacheDir = MuayThaiLabeledFixtureRunner.testVideosDirectory()
            .appendingPathComponent("cache_device", isDirectory: true)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: committedCacheDir.path, isDirectory: &isDir), isDir.boolValue {
            setenv("MOVEAI_POSE_CACHE_SUBDIR", "cache_device", 1)
            return "cache_device"
        }

        return ".cache"
    }

    private func captureEnv(_ keys: [String]) -> [String: String?] {
        var snapshot: [String: String?] = [:]
        for key in keys {
            snapshot[key] = ProcessInfo.processInfo.environment[key]
        }
        return snapshot
    }

    private func restoreEnv(_ snapshot: [String: String?]) {
        for (key, value) in snapshot {
            if let value {
                setenv(key, value, 1)
            } else {
                unsetenv(key)
            }
        }
    }

    private func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }

    private func round3(_ value: Double) -> Double {
        (value * 1000.0).rounded() / 1000.0
    }

    private static func formatNumber(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private func formatNumber(_ value: Double) -> String {
        Self.formatNumber(value)
    }

    // MARK: - Scorecard Persistence & Markdown Rendering

    private static func buildScorecard() -> BenchmarkScorecard {
        let squatTotal = squatReport?.totalCases ?? 0
        let squatPassed = squatReport?.passedCases ?? 0
        let muayThaiTotal = muayThaiReport?.totalCases ?? 0
        let muayThaiPassed = muayThaiReport?.passedCases ?? 0
        let runningTotal = runningReport?.totalCases ?? 0
        let runningPassed = runningReport?.passedCases ?? 0

        let totalCases = squatTotal + muayThaiTotal + runningTotal
        let passedCases = squatPassed + muayThaiPassed + runningPassed
        let failedCases = totalCases - passedCases

        var skippedSports: [String] = []
        if squatReport?.status == "skipped" { skippedSports.append("squat") }
        if muayThaiReport?.status == "skipped" { skippedSports.append("muay_thai") }
        if runningReport?.status == "skipped" { skippedSports.append("running") }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        return BenchmarkScorecard(
            schemaVersion: 1,
            generatedAt: formatter.string(from: Date()),
            overallPassed: failedCases == 0,
            totalCases: totalCases,
            passedCases: passedCases,
            failedCases: failedCases,
            skippedSports: skippedSports,
            squat: squatReport,
            muayThai: muayThaiReport,
            running: runningReport
        )
    }

    private static func outputDirectoryURL() -> URL {
        let raw = ProcessInfo.processInfo.environment[outputDirectoryEnvKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let path = (raw?.isEmpty == false) ? raw! : defaultOutputDirectory
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func persistScorecard() {
        let scorecard = buildScorecard()
        let outputDir = outputDirectoryURL()

        do {
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonData = try encoder.encode(scorecard)
            try jsonData.write(to: outputDir.appendingPathComponent("scorecard.json"), options: .atomic)

            let markdown = renderMarkdown(scorecard)
            try markdown.write(
                to: outputDir.appendingPathComponent("scorecard.md"),
                atomically: true,
                encoding: .utf8
            )
        } catch {
            print("⚠️ MultiSportBenchmarkTests: failed to write scorecard to \(outputDir.path): \(error.localizedDescription)")
        }
    }

    private static func renderMarkdown(_ scorecard: BenchmarkScorecard) -> String {
        var lines: [String] = []
        let overallBadge = scorecard.overallPassed ? "PASS" : "FAIL"

        lines.append("# MoveAI Multi-Sport Benchmark Scorecard")
        lines.append("")
        lines.append("- **Status:** \(overallBadge)")
        lines.append("- **Generated:** \(scorecard.generatedAt)")
        lines.append("- **Cases:** \(scorecard.passedCases)/\(scorecard.totalCases) passed (\(scorecard.failedCases) failed)")
        if !scorecard.skippedSports.isEmpty {
            lines.append("- **Skipped Sports:** \(scorecard.skippedSports.joined(separator: ", "))")
        }
        lines.append("")
        lines.append("## Summary")
        lines.append("")
        lines.append("| Sport | Status | Cases Passed | Highlights |")
        lines.append("| --- | --- | --- | --- |")

        if let squat = scorecard.squat {
            lines.append("| Squat | \(squat.status.uppercased()) | \(squat.passedCases)/\(squat.totalCases) | Camera normalization, depthJudged parity, score-to-summary |")
        }
        if let muayThai = scorecard.muayThai {
            let autoDetectLabel = muayThai.autoDetectTotal > 0
                ? "auto-detect \(muayThai.autoDetectMatched)/\(muayThai.autoDetectTotal)"
                : "auto-detect n/a"
            let strikeLabel = muayThai.strikeExpectationsTotal > 0
                ? "exact strikes \(muayThai.exactStrikeMatches)/\(muayThai.strikeExpectationsTotal)"
                : "strikes n/a"
            let avgScoreLabel = muayThai.averageScore.map { "avg score \(formatNumber($0))" } ?? "avg score n/a"
            lines.append("| Muay Thai | \(muayThai.status.uppercased()) | \(muayThai.passedCases)/\(muayThai.totalCases) | \(autoDetectLabel), \(strikeLabel), \(avgScoreLabel) (cache: `\(muayThai.cacheSubdir)`) |")
        }
        if let running = scorecard.running {
            lines.append("| Running | \(running.status.uppercased()) | \(running.passedCases)/\(running.totalCases) | Clean gait, cadence, lean, overstriding, capture-quality gate |")
        }

        if let squat = scorecard.squat, !squat.cases.isEmpty {
            lines.append("")
            lines.append("## Squat")
            lines.append("")
            lines.append("| Case | Status | Reps | Camera | Depth Judged | Score | Summary (Good/Attn) | Issues |")
            lines.append("| --- | --- | --- | --- | --- | --- | --- | --- |")
            for item in squat.cases {
                let status = item.passed ? "PASS" : "FAIL"
                let repsText = item.expectedValidSquat
                    ? "\(item.actualReps)/\(item.expectedReps ?? item.actualReps)"
                    : "\(item.actualReps) (rejected)"
                let cameraText = item.actualCameraAngle ?? "-"
                let depthText = item.actualDepthJudged.map { $0 ? "yes" : "no" } ?? "-"
                let scoreText = item.score.map(formatNumber) ?? "-"
                let summaryText: String
                if let good = item.goodUnits, let attn = item.unitsNeedingAttention {
                    summaryText = "\(good)/\(attn)"
                } else {
                    summaryText = "-"
                }
                let issuesText = item.issueKinds.isEmpty ? "-" : item.issueKinds.joined(separator: ", ")
                lines.append("| `\(item.id)` | \(status) | \(repsText) | \(cameraText) | \(depthText) | \(scoreText) | \(summaryText) | \(issuesText) |")
            }
        }

        if let muayThai = scorecard.muayThai, !muayThai.cases.isEmpty {
            lines.append("")
            lines.append("## Muay Thai")
            lines.append("")
            lines.append("| Fixture | Status | Mode | Technique | Strikes (Got/Exp) | Score | Summary (Good/Attn) | Issues |")
            lines.append("| --- | --- | --- | --- | --- | --- | --- | --- |")
            for item in muayThai.cases {
                let status = item.passed ? "PASS" : "FAIL"
                let techText = item.detectedTechnique ?? "-"
                let expStrikes = item.expectedStrikes.map(String.init) ?? "-"
                let strikesText = "\(item.actualStrikes)/\(expStrikes)"
                let summaryText = "\(item.goodUnits)/\(item.unitsNeedingAttention)"
                let issuesText = item.issueKinds.isEmpty ? "-" : item.issueKinds.joined(separator: ", ")
                lines.append("| `\(item.id)` | \(status) | \(item.analysisMode) | \(techText) | \(strikesText) | \(formatNumber(item.score)) | \(summaryText) | \(issuesText) |")
            }
        }

        if let running = scorecard.running, !running.cases.isEmpty {
            lines.append("")
            lines.append("## Running")
            lines.append("")
            lines.append("| Case | Status | Score | Summary (Good/Attn) | Metrics | Issues |")
            lines.append("| --- | --- | --- | --- | --- | --- |")
            for item in running.cases {
                let status = item.passed ? "PASS" : "FAIL"
                let summaryText: String
                if item.hasSummary, let good = item.goodUnits, let attn = item.unitsNeedingAttention {
                    summaryText = "\(good)/\(attn)"
                } else {
                    summaryText = "nil"
                }
                let metricsText = item.metrics.isEmpty
                    ? "-"
                    : item.metrics.keys.sorted().map { "\($0)=\(formatNumber(item.metrics[$0] ?? 0))" }.joined(separator: ", ")
                let issuesText = item.issueKinds.isEmpty ? "-" : item.issueKinds.joined(separator: ", ")
                lines.append("| `\(item.id)` | \(status) | \(formatNumber(item.score)) | \(summaryText) | \(metricsText) | \(issuesText) |")
            }
        }

        let failureLines = collectFailureLines(from: scorecard)
        if !failureLines.isEmpty {
            lines.append("")
            lines.append("## Failures")
            lines.append("")
            for line in failureLines {
                lines.append("- \(line)")
            }
        }

        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func collectFailureLines(from scorecard: BenchmarkScorecard) -> [String] {
        var lines: [String] = []
        for item in scorecard.squat?.cases ?? [] where !item.failureReasons.isEmpty {
            lines.append("**[Squat] `\(item.id)`**: \(item.failureReasons.joined(separator: "; "))")
        }
        for item in scorecard.muayThai?.cases ?? [] where !item.failureReasons.isEmpty {
            lines.append("**[Muay Thai] `\(item.id)`**: \(item.failureReasons.joined(separator: "; "))")
        }
        for item in scorecard.running?.cases ?? [] where !item.failureReasons.isEmpty {
            lines.append("**[Running] `\(item.id)`**: \(item.failureReasons.joined(separator: "; "))")
        }
        return lines
    }
}
