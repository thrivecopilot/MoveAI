import XCTest
@testable import MoveAI

final class AnalysisSummaryBuilderTests: XCTestCase {
    func testBuildRepSummaryUsesRepsAndDepthMetrics() {
        let reps = [
            SquatRep(
                repNumber: 1,
                startFrame: 0,
                endFrame: 30,
                startTime: 0.0,
                endTime: 1.0,
                isFullRep: true,
                bottomFrame: 15,
                bottomTime: 0.5,
                reachedDepth: true,
                returnedToStart: true
            ),
            SquatRep(
                repNumber: 2,
                startFrame: 31,
                endFrame: 60,
                startTime: 1.05,
                endTime: 2.0,
                isFullRep: true,
                bottomFrame: 46,
                bottomTime: 1.5,
                reachedDepth: false,
                returnedToStart: true
            ),
            SquatRep(
                repNumber: 3,
                startFrame: 61,
                endFrame: 90,
                startTime: 2.05,
                endTime: 3.0,
                isFullRep: false,
                bottomFrame: 76,
                bottomTime: 2.5,
                reachedDepth: true,
                returnedToStart: false
            ),
        ]

        let depthMetrics = [
            DepthAnalysis(
                hipHeight: 0.42,
                kneeHeight: 0.50,
                isAtDepth: true,
                depthPercentage: 86,
                timestamp: Date(timeIntervalSince1970: 0.5),
                repNumber: 1
            ),
            DepthAnalysis(
                hipHeight: 0.45,
                kneeHeight: 0.48,
                isAtDepth: false,
                depthPercentage: 92,
                timestamp: Date(timeIntervalSince1970: 1.5),
                repNumber: 2
            ),
        ]

        let feedback = [
            FormFeedback(
                category: .posture,
                message: "Torso tipped forward",
                severity: .warning,
                timestamp: 1.5,
                repNumber: 2,
                issueKind: .squatForwardLean
            ),
            FormFeedback(
                category: .safety,
                message: "Camera angle/visibility limited analysis.",
                severity: .warning,
                timestamp: 0,
                repNumber: nil,
                issueKind: .squatCameraAngleLimited
            ),
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .squat,
            feedback: feedback,
            reps: reps,
            depthMetrics: depthMetrics
        )

        XCTAssertEqual(summary?.unitKind, .rep)
        XCTAssertEqual(summary?.totalUnits, 3)
        XCTAssertEqual(summary?.goodUnits, 1)
        XCTAssertEqual(summary?.unitsNeedingAttention, 2)
        XCTAssertEqual(summary?.warningEvents, 1)
    }

    func testBuildStrikeSummaryInfersAttemptsFromWarningTimestamps() {
        let feedback = [
            FormFeedback(
                category: .posture,
                message: "Turn your hip through the punch",
                severity: .critical,
                timestamp: 1.0,
                repNumber: nil,
                issueKind: .muayThaiCrossNoHipRotation
            ),
            FormFeedback(
                category: .safety,
                message: "Keep your rear hand on your cheek",
                severity: .warning,
                timestamp: 1.0,
                repNumber: nil,
                issueKind: .muayThaiJabRearHandDropping
            ),
            FormFeedback(
                category: .stability,
                message: "Avoid leaning forward on the teep",
                severity: .warning,
                timestamp: 2.0,
                repNumber: nil,
                issueKind: .muayThaiTeepFallingForward
            ),
            FormFeedback(
                category: .safety,
                message: "Analysis coverage limited",
                severity: .warning,
                timestamp: 0,
                repNumber: nil,
                issueKind: .muayThaiAnalysisCoverageLimited
            ),
            FormFeedback(
                category: .safety,
                message: "Detection quality limited",
                severity: .warning,
                timestamp: 0,
                repNumber: nil,
                issueKind: .muayThaiCaptureQualityLimited
            ),
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .muayThai,
            feedback: feedback,
            reps: nil,
            depthMetrics: nil,
            attemptsCount: 4,
            attemptsNeedingAttention: nil
        )

        XCTAssertEqual(summary?.unitKind, .strike)
        XCTAssertEqual(summary?.totalUnits, 4)
        XCTAssertEqual(summary?.unitsNeedingAttention, 2)
        XCTAssertEqual(summary?.goodUnits, 2)
        XCTAssertEqual(summary?.warningEvents, 3)
    }

    func testBuildStrikeSummaryUsesExplicitAttemptsNeedingAttention() {
        let feedback = [
            FormFeedback(
                category: .posture,
                message: "Turn your hip through the punch",
                severity: .warning,
                timestamp: 0.8,
                repNumber: nil,
                issueKind: .muayThaiCrossNoHipRotation
            ),
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .muayThai,
            feedback: feedback,
            reps: nil,
            depthMetrics: nil,
            attemptsCount: 5,
            attemptsNeedingAttention: 3
        )

        XCTAssertEqual(summary?.unitKind, .strike)
        XCTAssertEqual(summary?.totalUnits, 5)
        XCTAssertEqual(summary?.unitsNeedingAttention, 3)
        XCTAssertEqual(summary?.goodUnits, 2)
        XCTAssertEqual(summary?.warningEvents, 1)
    }

    func testBuildStrikeSummaryWithNoWarningsStillCountsStrikes() {
        let summary = AnalysisSummaryBuilder.build(
            movementType: .muayThai,
            feedback: [],
            reps: nil,
            depthMetrics: nil,
            attemptsCount: 3,
            attemptsNeedingAttention: 0
        )

        XCTAssertEqual(summary?.unitKind, .strike)
        XCTAssertEqual(summary?.totalUnits, 3)
        XCTAssertEqual(summary?.goodUnits, 3)
        XCTAssertEqual(summary?.unitsNeedingAttention, 0)
        XCTAssertEqual(summary?.warningEvents, 0)
    }

    func testBuildRunningSummaryProducesAttemptUnitsAndExcludesCaptureQualityWarning() {
        let feedback = [
            FormFeedback(
                category: .tempo,
                message: "Running cadence is low",
                severity: .warning,
                timestamp: 1.0,
                issueKind: .runningLowCadence
            ),
            FormFeedback(
                category: .posture,
                message: "Forward lean is elevated",
                severity: .warning,
                timestamp: 1.8,
                issueKind: .runningExcessiveForwardLean
            ),
            FormFeedback(
                category: .safety,
                message: "Running capture quality limited",
                severity: .warning,
                timestamp: 0.0,
                issueKind: .runningCaptureQualityLimited
            ),
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .running,
            feedback: feedback,
            reps: nil,
            depthMetrics: nil
        )

        XCTAssertEqual(summary?.unitKind, .attempt)
        XCTAssertEqual(summary?.totalUnits, 2)
        XCTAssertEqual(summary?.unitsNeedingAttention, 2)
        XCTAssertEqual(summary?.goodUnits, 0)
        XCTAssertEqual(summary?.warningEvents, 2)
    }

    func testAnalysisResultRoundTripWithoutSummaryDecodesNilSummary() throws {
        let original = AnalysisResult(
            score: 88,
            feedback: [
                FormFeedback(
                    category: .posture,
                    message: "Good posture",
                    severity: .good,
                    timestamp: 0.3
                )
            ]
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AnalysisResult.self, from: encoded)

        XCTAssertNil(decoded.analysisSummary)
        XCTAssertNil(decoded.detectedTechnique)
        XCTAssertNil(decoded.detectionConfidence)
    }

    func testAnalysisResultBackwardDecodeWithoutDetectionFields() throws {
        let json = """
        {
          "score": 92.0,
          "feedback": [],
          "timestamp": 0
        }
        """

        let decoded = try JSONDecoder().decode(AnalysisResult.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.score, 92.0, accuracy: 0.0001)
        XCTAssertNil(decoded.detectedTechnique)
        XCTAssertNil(decoded.detectionConfidence)
    }

    private func makeFullRep(_ index: Int) -> SquatRep {
        let startFrame = (index - 1) * 30
        let endFrame = index * 30
        let startTime = Double(index - 1)
        let endTime = Double(index)
        return SquatRep(
            repNumber: index,
            startFrame: startFrame,
            endFrame: endFrame,
            startTime: startTime,
            endTime: endTime,
            isFullRep: true,
            bottomFrame: startFrame + 15,
            bottomTime: startTime + 0.5,
            reachedDepth: true,
            returnedToStart: true
        )
    }

    func testBuildRepSummaryDoesNotFlagFrontViewUnjudgedDepthAsNeedingAttention() {
        let reps: [SquatRep] = [makeFullRep(1), makeFullRep(2), makeFullRep(3)]

        // Front-view hip-vs-knee depth reads false because thighs point at the camera.
        let depthMetrics: [DepthAnalysis] = reps.map { rep in
            DepthAnalysis(
                hipHeight: 0.55,
                kneeHeight: 0.50,
                isAtDepth: false,
                depthPercentage: 75,
                timestamp: Date(timeIntervalSince1970: rep.bottomTime),
                repNumber: rep.repNumber
            )
        }

        let summary = AnalysisSummaryBuilder.build(
            movementType: .squat,
            feedback: [],
            reps: reps,
            depthMetrics: depthMetrics,
            judgeDepth: false
        )

        XCTAssertEqual(summary?.totalUnits, 3)
        XCTAssertEqual(summary?.goodUnits, 3)
        XCTAssertEqual(summary?.unitsNeedingAttention, 0)
        XCTAssertEqual(summary?.warningEvents, 0)
    }

    func testBuildRepSummaryCountsRepsWithNonDepthWarningsAsNeedingAttention() {
        let reps: [SquatRep] = [makeFullRep(1), makeFullRep(2)]

        let depthMetrics: [DepthAnalysis] = reps.map { rep in
            DepthAnalysis(
                hipHeight: 0.42,
                kneeHeight: 0.50,
                isAtDepth: true,
                depthPercentage: 100,
                timestamp: Date(timeIntervalSince1970: rep.bottomTime),
                repNumber: rep.repNumber
            )
        }

        let feedback = [
            FormFeedback(
                category: .safety,
                message: "Knees caving inward",
                severity: .critical,
                timestamp: 0.5,
                repNumber: 1,
                issueKind: .squatKneeValgus
            )
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .squat,
            feedback: feedback,
            reps: reps,
            depthMetrics: depthMetrics,
            judgeDepth: true
        )

        XCTAssertEqual(summary?.totalUnits, 2)
        XCTAssertEqual(summary?.goodUnits, 1)
        XCTAssertEqual(summary?.unitsNeedingAttention, 1)
        XCTAssertEqual(summary?.warningEvents, 1)
    }

    func testBuildRepSummaryMatchesSquatAnalyzerAnyFrameAtDepthRule() {
        let rep = makeFullRep(1)

        // Frame A reached depth; Frame B has slightly higher percentage but isAtDepth=false.
        let depthMetrics = [
            DepthAnalysis(hipHeight: 0.40, kneeHeight: 0.45, isAtDepth: true, depthPercentage: 95, timestamp: Date(timeIntervalSince1970: 0.48), repNumber: 1),
            DepthAnalysis(hipHeight: 0.46, kneeHeight: 0.45, isAtDepth: false, depthPercentage: 99, timestamp: Date(timeIntervalSince1970: 0.52), repNumber: 1),
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .squat,
            feedback: [],
            reps: [rep],
            depthMetrics: depthMetrics,
            judgeDepth: true
        )

        XCTAssertEqual(summary?.goodUnits, 1)
        XCTAssertEqual(summary?.unitsNeedingAttention, 0)
    }

    func testBuildLegacyReconcilesPersistedFrontViewScore100Summary() {
        let reps: [SquatRep] = [makeFullRep(1), makeFullRep(2), makeFullRep(3)]

        let staleSummary = AnalysisSummary(
            unitKind: .rep,
            totalUnits: 3,
            goodUnits: 0,
            unitsNeedingAttention: 3,
            warningEvents: 0
        )

        let depthMetrics: [DepthAnalysis] = reps.map { rep in
            DepthAnalysis(
                hipHeight: 0.55,
                kneeHeight: 0.50,
                isAtDepth: false,
                depthPercentage: 70,
                timestamp: Date(timeIntervalSince1970: rep.bottomTime),
                repNumber: rep.repNumber
            )
        }

        let result = AnalysisResult(
            score: 100,
            feedback: [],
            reps: reps,
            depthMetrics: depthMetrics,
            analysisSummary: staleSummary
        )

        let reconciled = AnalysisSummaryBuilder.buildLegacy(from: result)
        XCTAssertEqual(reconciled?.totalUnits, 3)
        XCTAssertEqual(reconciled?.goodUnits, 3)
        XCTAssertEqual(reconciled?.unitsNeedingAttention, 0)
    }

    func testBuildRunningSummaryReturnsNilWhenOnlyCaptureQualityWarningExists() {
        let feedback = [
            FormFeedback(
                category: .safety,
                message: "Running capture quality limited",
                severity: .warning,
                timestamp: 0,
                issueKind: .runningCaptureQualityLimited
            )
        ]

        let summary = AnalysisSummaryBuilder.build(
            movementType: .running,
            feedback: feedback,
            reps: nil,
            depthMetrics: nil
        )

        XCTAssertNil(summary)
    }

    func testAnalysisResultRoundTripPreservesCameraAngle() throws {
        let original = AnalysisResult(
            score: 100,
            feedback: [],
            cameraAngle: .front
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AnalysisResult.self, from: encoded)

        XCTAssertEqual(decoded.cameraAngle, .front)
    }

    func testAnalysisResultBackwardDecodeWithoutCameraAngle() throws {
        let json = """
        {
          "score": 85.0,
          "feedback": [],
          "timestamp": 0
        }
        """

        let decoded = try JSONDecoder().decode(AnalysisResult.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.score, 85.0, accuracy: 0.0001)
        XCTAssertNil(decoded.cameraAngle)
    }

    func testSummariesSavedBeforeUncheckedUnitsStillLoad() throws {
        let old = #"{"unitKind":"strike","totalUnits":5,"goodUnits":4,"unitsNeedingAttention":1,"warningEvents":1}"#
        let summary = try JSONDecoder().decode(AnalysisSummary.self, from: Data(old.utf8))

        XCTAssertNil(summary.uncheckedUnits)
        XCTAssertEqual(summary.checkedUnits, 5)
    }
}
