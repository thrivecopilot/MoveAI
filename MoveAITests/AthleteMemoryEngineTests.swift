import XCTest
@testable import MoveAI

final class AthleteMemoryEngineTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_735_689_600)

    // MARK: - Empty & Single-Session Edge Cases

    func testBuildSnapshot_emptyHistoryReturnsNilAndCalibratingCue() {
        let snapshot = AthleteMemoryEngine.buildSnapshot(sessions: [], movement: .squat)
        XCTAssertNil(snapshot)

        let baseline = AthleteMemoryEngine.buildBaseline(from: [], movement: .squat)
        XCTAssertNil(baseline)

        let cue = AthleteMemoryEngine.evaluateCueEffectiveness(from: [], movement: .squat)
        XCTAssertEqual(cue.status, .calibrating)
        XCTAssertEqual(cue.headline, "Building Baseline")
        XCTAssertEqual(cue.sessionsEvaluated, 0)
        XCTAssertEqual(cue.sessionsNeededForBaseline, 3)
        XCTAssertNil(cue.alternateCue)
    }

    func testBuildSnapshot_singleAnalyzedSessionBuildsBaselineWithoutComparison() throws {
        let only = makeSession(
            daysAgo: 1,
            movement: .squat,
            score: 84,
            feedback: [feedback(.squatHeelsLift)],
            cameraAngle: .side,
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 5, goodUnits: 4, unitsNeedingAttention: 1, warningEvents: 1)
        )
        let unanalyzed = makeSession(daysAgo: 0, movement: .squat, score: nil, feedback: nil)
        let otherMovement = makeSession(daysAgo: 2, movement: .running, score: 95, feedback: [])

        let snapshot = try XCTUnwrap(
            AthleteMemoryEngine.buildSnapshot(sessions: [only, unanalyzed, otherMovement], movement: .squat)
        )

        XCTAssertEqual(snapshot.movement, .squat)
        XCTAssertEqual(snapshot.baseline.personalBestSessionId, only.id)
        XCTAssertEqual(snapshot.baseline.personalBestScore, 84, accuracy: 0.001)
        XCTAssertEqual(snapshot.baseline.averageScore, 84, accuracy: 0.001)
        XCTAssertEqual(snapshot.baseline.totalAnalyzedSessions, 1)
        XCTAssertEqual(snapshot.baseline.dominantCameraAngle, .side)
        XCTAssertEqual(snapshot.baseline.personalGoodUnitRate ?? -1, 0.8, accuracy: 0.001)

        XCTAssertNil(snapshot.bestVsLatest, "Single analyzed session should not compare against itself")
        XCTAssertEqual(snapshot.cueEffectiveness.status, .calibrating)
        XCTAssertEqual(snapshot.cueEffectiveness.sessionsNeededForBaseline, 2)
    }

    // MARK: - Camera Coverage

    func testFrontViewSquatIsNeverAPersonalBestAndClearsNothing() throws {
        let side = makeSession(daysAgo: 3, movement: .squat, score: 80, feedback: [feedback(.squatDepthTooShallow)], cameraAngle: .side)
        let front = makeSession(daysAgo: 1, movement: .squat, score: 100, feedback: [], cameraAngle: .front)

        XCTAssertNil(AthleteMemoryEngine.compareSession(front, against: [side, front]))

        let snapshot = try XCTUnwrap(AthleteMemoryEngine.buildSnapshot(sessions: [side, front], movement: .squat))
        XCTAssertEqual(snapshot.baseline.personalBestSessionId, side.id)
        XCTAssertTrue(snapshot.baseline.personalBestJudgedDepth)
        XCTAssertFalse(snapshot.latestJudgedDepth)
        XCTAssertNil(snapshot.bestVsLatest)
    }

    func testCompareSession_clearsOnlyIssuesTheCameraCouldSee() throws {
        let front = makeSession(daysAgo: 5, movement: .squat, score: 100, feedback: [feedback(.squatKneeValgus)], cameraAngle: .front)
        let earlierSide = makeSession(daysAgo: 3, movement: .squat, score: 80, feedback: [feedback(.squatDepthTooShallow)], cameraAngle: .side)
        let latestSide = makeSession(daysAgo: 1, movement: .squat, score: 90, feedback: [], cameraAngle: .side)

        let insight = try XCTUnwrap(
            AthleteMemoryEngine.compareSession(latestSide, against: [front, earlierSide, latestSide])
        )
        XCTAssertEqual(insight.referenceBestSessionId, earlierSide.id, "The front view score leaves out depth")
        XCTAssertTrue(insight.isNewPersonalBest)
        XCTAssertEqual(insight.resolvedIssues, [.squatDepthTooShallow], "A side view can't clear knee valgus")
    }

    func testCompareSession_cameraLimitedClipIsNotCompared() {
        let side = makeSession(daysAgo: 3, movement: .squat, score: 80, feedback: [], cameraAngle: .side)
        let limited = makeSession(daysAgo: 1, movement: .squat, score: 100, feedback: [feedback(.squatCameraAngleLimited)], cameraAngle: .diagonal)
        XCTAssertNil(AthleteMemoryEngine.compareSession(limited, against: [side, limited]))
    }

    func testFrontViewClipsDoNotMakeADepthCueLookLikeItIsWorking() {
        let sides = (3...5).map {
            makeSession(daysAgo: $0, movement: .squat, score: 80, feedback: [feedback(.squatDepthTooShallow)], cameraAngle: .side)
        }
        let fronts = (1...2).map {
            makeSession(daysAgo: $0, movement: .squat, score: 100, feedback: [], cameraAngle: .front)
        }
        let cue = AthleteMemoryEngine.evaluateCueEffectiveness(from: sides + fronts, movement: .squat)
        XCTAssertEqual(cue.issueKind, .squatDepthTooShallow)
        XCTAssertEqual(cue.status, .plateaued)

        let trends = TrendsInsightsEngine.buildSnapshot(sessions: sides + fronts, movement: .squat)
        XCTAssertNotEqual(trends.primaryFix?.direction, .improving)
    }

    // MARK: - Movement Baseline

    func testBuildBaseline_computesAveragesDominantContextAndGoodUnitRate() throws {
        let s1 = makeSession(
            daysAgo: 5,
            movement: .muayThai,
            fightStance: .southpaw,
            score: 76,
            feedback: [feedback(.muayThaiJabRearHandDropping)],
            cameraAngle: .front,
            summary: AnalysisSummary(unitKind: .strike, totalUnits: 10, goodUnits: 6, unitsNeedingAttention: 4, warningEvents: 2)
        )
        let s2 = makeSession(
            daysAgo: 3,
            movement: .muayThai,
            fightStance: .orthodox,
            score: 91,
            feedback: [],
            cameraAngle: .diagonal,
            summary: AnalysisSummary(unitKind: .strike, totalUnits: 10, goodUnits: 9, unitsNeedingAttention: 1, warningEvents: 0)
        )
        let s3 = makeSession(
            daysAgo: 1,
            movement: .muayThai,
            fightStance: .orthodox,
            score: 82,
            feedback: [],
            cameraAngle: .diagonal,
            summary: AnalysisSummary(unitKind: .strike, totalUnits: 10, goodUnits: 9, unitsNeedingAttention: 1, warningEvents: 0)
        )
        let s4 = makeSession(
            daysAgo: 2,
            movement: .muayThai,
            fightStance: .unknown,
            score: 79,
            feedback: [],
            cameraAngle: nil,
            summary: nil
        )

        let baseline = try XCTUnwrap(
            AthleteMemoryEngine.buildBaseline(from: [s1, s2, s3, s4], movement: .muayThai)
        )

        XCTAssertEqual(baseline.personalBestSessionId, s2.id)
        XCTAssertEqual(baseline.personalBestScore, 91, accuracy: 0.001)
        XCTAssertEqual(baseline.personalBestDate, s2.timestamp)
        XCTAssertEqual(baseline.averageScore, (76 + 91 + 82 + 79) / 4.0, accuracy: 0.001)
        XCTAssertEqual(baseline.totalAnalyzedSessions, 4)
        XCTAssertEqual(baseline.dominantCameraAngle, .diagonal)
        XCTAssertEqual(baseline.dominantFightStance, .orthodox)
        // Total good units: 6 + 9 + 9 = 24 out of 30 -> 0.80
        XCTAssertEqual(baseline.personalGoodUnitRate ?? -1, 0.80, accuracy: 0.001)
    }

    // MARK: - Best vs. Latest & PR Detection

    func testHistoricalComparisonDoesNotTreatALaterClipAsAPreviousBest() throws {
        let first = makeSession(daysAgo: 3, score: 90, feedback: [])
        let later = makeSession(daysAgo: 1, score: 80, feedback: [])
        XCTAssertNil(AthleteMemoryEngine.compareSession(first, against: [later, first]))
    }

    func testHistoricalComparisonStaysTheSameAfterALaterRecord() throws {
        let previous = makeSession(daysAgo: 4, score: 75, feedback: [])
        let target = makeSession(daysAgo: 3, score: 85, feedback: [])
        let simultaneous = makeSession(daysAgo: 3, score: 92, feedback: [])
        let later = makeSession(daysAgo: 1, score: 95, feedback: [])
        let firstComparison = try XCTUnwrap(AthleteMemoryEngine.compareSession(target, against: [target, previous]))
        let history = [simultaneous, previous, later, target]
        XCTAssertTrue(firstComparison.isNewPersonalBest)
        XCTAssertEqual(firstComparison.referenceBestSessionId, previous.id)
        XCTAssertEqual(AthleteMemoryEngine.compareSession(target, against: history), firstComparison)
        let latest = try XCTUnwrap(AthleteMemoryEngine.buildSnapshot(sessions: history, movement: .squat))
        XCTAssertEqual(latest.baseline.personalBestSessionId, later.id)
        XCTAssertEqual(latest.bestVsLatest?.referenceBestSessionId, simultaneous.id)
    }

    func testCompareSession_detectsNewPersonalBestGoodUnitDeltaAndResolvedIssues() throws {
        let older = makeSession(
            daysAgo: 4,
            score: 74,
            feedback: [
                feedback(.squatHeelsLift),
                feedback(.squatKneeValgus),
                feedback(.squatCameraAngleLimited),
            ],
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 5, goodUnits: 2, unitsNeedingAttention: 3, warningEvents: 2)
        )
        let priorBest = makeSession(
            daysAgo: 2,
            score: 82,
            feedback: [feedback(.squatHeelsLift)],
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 5, goodUnits: 3, unitsNeedingAttention: 2, warningEvents: 1)
        )
        let latestPR = makeSession(
            daysAgo: 1,
            score: 92,
            feedback: [],
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 5, goodUnits: 5, unitsNeedingAttention: 0, warningEvents: 0)
        )

        let comparison = try XCTUnwrap(
            AthleteMemoryEngine.compareSession(latestPR, against: [older, priorBest, latestPR])
        )

        XCTAssertTrue(comparison.isNewPersonalBest)
        XCTAssertFalse(comparison.isMatchedPersonalBest)
        XCTAssertEqual(comparison.referenceBestSessionId, priorBest.id)
        XCTAssertEqual(comparison.scoreDelta, 10, accuracy: 0.001)
        XCTAssertEqual(comparison.formattedScoreDelta, "+10")
        XCTAssertEqual(comparison.badgeLabel, "NEW PR")
        XCTAssertEqual(comparison.headline, "New Personal Best!")
        // Latest good rate 1.0 vs priorBest 0.6 -> +0.4
        XCTAssertEqual(comparison.goodUnitRateDelta ?? -1, 0.4, accuracy: 0.001)
        XCTAssertEqual(comparison.formattedGoodUnitRateDelta, "+40%")
        // heelsLift appeared in 2 prior sessions, kneeValgus in 1; camera angle warning excluded
        XCTAssertEqual(comparison.resolvedIssues, [.squatHeelsLift, .squatKneeValgus])
        XCTAssertFalse(comparison.resolvedIssues.contains(.squatCameraAngleLimited))
    }

    func testCompareSession_belowPersonalBestReportsGapAndResolvedIssues() throws {
        let best = makeSession(
            daysAgo: 3,
            score: 90,
            feedback: [feedback(.squatForwardLean)],
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 4, goodUnits: 4, unitsNeedingAttention: 0, warningEvents: 0)
        )
        let latest = makeSession(
            daysAgo: 1,
            score: 83,
            feedback: [feedback(.squatDepthTooShallow)],
            summary: AnalysisSummary(unitKind: .rep, totalUnits: 4, goodUnits: 3, unitsNeedingAttention: 1, warningEvents: 1)
        )

        let comparison = try XCTUnwrap(
            AthleteMemoryEngine.compareSession(latest, against: [best, latest])
        )

        XCTAssertFalse(comparison.isNewPersonalBest)
        XCTAssertFalse(comparison.isMatchedPersonalBest)
        XCTAssertEqual(comparison.referenceBestSessionId, best.id)
        XCTAssertEqual(comparison.scoreDelta, -7, accuracy: 0.001)
        XCTAssertEqual(comparison.formattedScoreDelta, "-7")
        XCTAssertEqual(comparison.headline, "7 pts from Personal Best")
        XCTAssertEqual(comparison.goodUnitRateDelta ?? 1, -0.25, accuracy: 0.001)
        XCTAssertEqual(comparison.resolvedIssues, [.squatForwardLean])
        XCTAssertTrue(comparison.detail.contains("Personal best is 90"))
    }

    func testCompareSession_matchedPersonalBestFlagsTie() throws {
        let earlier = makeSession(daysAgo: 3, score: 88, feedback: [])
        let latest = makeSession(daysAgo: 1, score: 88, feedback: [])

        let comparison = try XCTUnwrap(
            AthleteMemoryEngine.compareSession(latest, against: [earlier, latest])
        )

        XCTAssertFalse(comparison.isNewPersonalBest)
        XCTAssertTrue(comparison.isMatchedPersonalBest)
        XCTAssertEqual(comparison.scoreDelta, 0, accuracy: 0.001)
        XCTAssertEqual(comparison.formattedScoreDelta, "0")
        XCTAssertEqual(comparison.headline, "Matched Personal Best")
        XCTAssertEqual(comparison.badgeLabel, "TIED PR")
    }

    // MARK: - Cue Effectiveness States

    func testCueEffectiveness_workingWhenBurdenDropsAtLeast25Percent() {
        // Prior 3 sessions: critical heelsLift (2.0 each -> avg 2.0)
        // Newest 2 sessions: 1 warning total across 2 sessions (avg 0.5 -> 75% drop)
        let sessions: [Session] = [
            makeSession(daysAgo: 1, score: 89, feedback: []),
            makeSession(daysAgo: 2, score: 84, feedback: [feedback(.squatHeelsLift, severity: .warning)]),
            makeSession(daysAgo: 3, score: 74, feedback: [feedback(.squatHeelsLift, severity: .critical)]),
            makeSession(daysAgo: 4, score: 72, feedback: [feedback(.squatHeelsLift, severity: .critical)]),
            makeSession(daysAgo: 5, score: 70, feedback: [feedback(.squatHeelsLift, severity: .critical)]),
        ]

        let insight = AthleteMemoryEngine.evaluateCueEffectiveness(from: sessions, movement: .squat)

        XCTAssertEqual(insight.status, .working)
        XCTAssertEqual(insight.status.pillTitle, "CUE WORKING")
        XCTAssertEqual(insight.headline, "Cue Working")
        XCTAssertEqual(insight.issueKind, .squatHeelsLift)
        XCTAssertEqual(insight.burdenDropPercent, 75)
        XCTAssertNil(insight.alternateCue)
        XCTAssertTrue(insight.detail.contains("75%"))
    }

    func testCueEffectiveness_plateauedRotatesToDistinctAlternateCue() {
        // Seen across 4 sessions with flat/worsening burden -> must adapt cue
        let sessions: [Session] = [
            makeSession(daysAgo: 1, score: 70, feedback: [feedback(.squatKneeValgus, severity: .critical)]),
            makeSession(daysAgo: 2, score: 71, feedback: [feedback(.squatKneeValgus, severity: .warning)]),
            makeSession(daysAgo: 3, score: 72, feedback: [feedback(.squatKneeValgus, severity: .warning)]),
            makeSession(daysAgo: 4, score: 73, feedback: [feedback(.squatKneeValgus, severity: .warning)]),
        ]

        let insight = AthleteMemoryEngine.evaluateCueEffectiveness(from: sessions, movement: .squat)

        XCTAssertEqual(insight.status, .plateaued)
        XCTAssertEqual(insight.status.pillTitle, "ADAPT CUE")
        XCTAssertEqual(insight.headline, "Try Alternate Cue")
        XCTAssertEqual(insight.issueKind, .squatKneeValgus)
        XCTAssertNotNil(insight.primaryCue)
        XCTAssertNotNil(insight.alternateCue)
        XCTAssertNotEqual(
            insight.alternateCue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            insight.primaryCue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )

        // Adding a 5th plateaued session rotates to another distinct cue
        let fiveSessions = sessions + [
            makeSession(daysAgo: 5, score: 74, feedback: [feedback(.squatKneeValgus, severity: .warning)])
        ]
        let rotatedInsight = AthleteMemoryEngine.evaluateCueEffectiveness(from: fiveSessions, movement: .squat)
        XCTAssertEqual(rotatedInsight.status, .plateaued)
        XCTAssertNotNil(rotatedInsight.alternateCue)
        XCTAssertNotEqual(rotatedInsight.alternateCue, insight.alternateCue)
    }

    func testCueEffectiveness_plateauedWorksAcrossMuayThaiAndRunning() {
        let muayThaiSessions: [Session] = [
            makeSession(daysAgo: 1, movement: .muayThai, score: 72, feedback: [feedback(.muayThaiJabRearHandDropping, severity: .warning)]),
            makeSession(daysAgo: 2, movement: .muayThai, score: 73, feedback: [feedback(.muayThaiJabRearHandDropping, severity: .warning)]),
            makeSession(daysAgo: 3, movement: .muayThai, score: 74, feedback: [feedback(.muayThaiJabRearHandDropping, severity: .warning)]),
        ]
        let mtInsight = AthleteMemoryEngine.evaluateCueEffectiveness(from: muayThaiSessions, movement: .muayThai)
        XCTAssertEqual(mtInsight.status, .plateaued)
        XCTAssertNotNil(mtInsight.alternateCue)
        XCTAssertNotEqual(mtInsight.alternateCue?.lowercased(), mtInsight.primaryCue?.lowercased())

        let runningSessions: [Session] = [
            makeSession(daysAgo: 1, movement: .running, score: 74, feedback: [feedback(.runningOverstriding, severity: .warning)]),
            makeSession(daysAgo: 2, movement: .running, score: 75, feedback: [feedback(.runningOverstriding, severity: .warning)]),
            makeSession(daysAgo: 3, movement: .running, score: 76, feedback: [feedback(.runningOverstriding, severity: .warning)]),
        ]
        let runInsight = AthleteMemoryEngine.evaluateCueEffectiveness(from: runningSessions, movement: .running)
        XCTAssertEqual(runInsight.status, .plateaued)
        XCTAssertNotNil(runInsight.alternateCue)
        XCTAssertNotEqual(runInsight.alternateCue?.lowercased(), runInsight.primaryCue?.lowercased())
    }

    func testCueEffectiveness_calibratingWhenFewerThanThreeSessions() {
        let sessions: [Session] = [
            makeSession(daysAgo: 1, score: 78, feedback: [feedback(.squatForwardLean)]),
            makeSession(daysAgo: 2, score: 75, feedback: [feedback(.squatForwardLean)]),
        ]

        let insight = AthleteMemoryEngine.evaluateCueEffectiveness(from: sessions, movement: .squat)

        XCTAssertEqual(insight.status, .calibrating)
        XCTAssertEqual(insight.status.pillTitle, "CALIBRATING")
        XCTAssertEqual(insight.headline, "Building Baseline")
        XCTAssertEqual(insight.sessionsEvaluated, 2)
        XCTAssertEqual(insight.sessionsNeededForBaseline, 1)
        XCTAssertNil(insight.alternateCue)
        XCTAssertTrue(insight.detail.contains("1 more"))
    }

    func testCueEffectiveness_cleanSessionsWithAtLeastThreeClipsReportWorking() {
        let sessions: [Session] = [
            makeSession(daysAgo: 1, score: 96, feedback: []),
            makeSession(daysAgo: 2, score: 94, feedback: []),
            makeSession(daysAgo: 3, score: 92, feedback: []),
        ]

        let insight = AthleteMemoryEngine.evaluateCueEffectiveness(from: sessions, movement: .squat)
        XCTAssertEqual(insight.status, .working)
        XCTAssertNil(insight.issueKind)
        XCTAssertNil(insight.alternateCue)
    }

    // MARK: - TrendsSnapshot Integration

    func testTrendsSnapshot_attachesAthleteMemory() throws {
        let emptySnapshot = TrendsInsightsEngine.buildSnapshot(sessions: [], movement: .squat)
        XCTAssertNil(emptySnapshot.athleteMemory)

        let sessions: [Session] = [
            makeSession(daysAgo: 1, score: 91, feedback: []),
            makeSession(daysAgo: 2, score: 85, feedback: [feedback(.squatHeelsLift, severity: .warning)]),
            makeSession(daysAgo: 3, score: 77, feedback: [feedback(.squatHeelsLift, severity: .critical)]),
        ]
        let snapshot = TrendsInsightsEngine.buildSnapshot(sessions: sessions, movement: .squat)
        let memory = try XCTUnwrap(snapshot.athleteMemory)

        XCTAssertEqual(memory.baseline.personalBestScore, 91, accuracy: 0.001)
        XCTAssertTrue(memory.bestVsLatest?.isNewPersonalBest == true)
        XCTAssertEqual(memory.cueEffectiveness.status, .working)
    }

    // MARK: - Helpers

    private func feedback(_ kind: MovementIssueKind, severity: FeedbackSeverity = .warning) -> FormFeedback {
        FormFeedback(
            category: .safety,
            message: kind.rawValue,
            severity: severity,
            timestamp: 1.0,
            issueKind: kind
        )
    }

    private func makeSession(
        daysAgo: Int,
        movement: MovementType = .squat,
        fightStance: FightStance? = nil,
        score: Double?,
        feedback: [FormFeedback]?,
        cameraAngle: CameraAngle? = nil,
        summary: AnalysisSummary? = nil
    ) -> Session {
        let result: AnalysisResult? = {
            guard let score, let feedback else { return nil }
            return AnalysisResult(
                score: score,
                feedback: feedback,
                analysisSummary: summary,
                cameraAngle: cameraAngle
            )
        }()

        return Session(
            movementType: movement,
            fightStance: fightStance,
            videoURL: URL(fileURLWithPath: "/dev/null"),
            timestamp: Calendar(identifier: .gregorian).date(byAdding: .day, value: -daysAgo, to: baseDate) ?? baseDate,
            analysisResult: result,
            notes: nil,
            isRecordedLive: false
        )
    }
}
