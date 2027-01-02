import XCTest
@testable import MoveAI

final class CoachingTests: XCTestCase {
    private func item(
        _ kind: MovementIssueKind?,
        _ severity: FeedbackSeverity = .warning,
        at time: Double = 1,
        rep: Int? = 1,
        message: String = "message"
    ) -> FormFeedback {
        FormFeedback(
            category: .posture, message: message, severity: severity,
            timestamp: time, repNumber: rep, issueKind: kind
        )
    }

    private func session(_ kinds: [MovementIssueKind], score: Double, daysAgo: Int) -> Session {
        Session(
            movementType: .squat,
            videoURL: URL(fileURLWithPath: "/tmp/none.mov"),
            timestamp: Date(timeIntervalSince1970: 1_760_000_000 - Double(daysAgo) * 86_400),
            analysisResult: AnalysisResult(score: score, feedback: kinds.map { item($0) }),
            poseData: nil,
            notes: nil
        )
    }

    // MARK: - Words

    func testEveryFaultHasShortWords() {
        for kind in MovementIssueKind.allCases {
            guard let lines = CoachLines.lines(for: kind) else {
                XCTFail("\(kind.rawValue) has no words")
                continue
            }
            XCTAssertFalse(lines.fault.isEmpty, kind.rawValue)
            XCTAssertLessThanOrEqual(lines.fault.count, 30, "\(kind.rawValue): \(lines.fault)")
        }
    }

    // MARK: - Checks

    func testPassedAndUnjudgedChecksAreToldApart() throws {
        func summary(_ checks: FormChecks?, _ feedback: [FormFeedback] = []) -> (headline: String, detail: String, skipped: String?)? {
            FormFault.checksSummary(in: AnalysisResult(score: 100, feedback: feedback, checks: checks))
        }
        let mixed = FormChecks(passed: [.squatDepthTooShallow, .squatForwardLean], notJudged: [.squatKneeValgus])
        XCTAssertEqual(summary(mixed)?.headline, "2 checks passed")
        XCTAssertEqual(summary(mixed)?.detail, "Hips passed your knees. Chest stayed up. 1 check couldn't be judged.")
        XCTAssertEqual(summary(mixed)?.skipped, "1 check couldn't be judged.")
        let unjudged = FormChecks(passed: [], notJudged: [.squatKneeValgus, .squatForwardLean])
        XCTAssertEqual(summary(unjudged)?.headline, "No faults seen")
        XCTAssertEqual(summary(unjudged)?.detail, "2 checks couldn't be judged.")
        XCTAssertNil(summary(nil), "Older sessions have no list of checks")
        XCTAssertNil(summary(mixed, [item(.squatKneeValgus)]), "The fault comes first")
        XCTAssertNil(summary(mixed, [item(.squatCameraAngleLimited)]), "Filming advice comes first")

        let partial = FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatForwardLean],
                                 leanCoverage: .init(judged: 2, total: 3))
        XCTAssertTrue(try XCTUnwrap(summary(partial)).detail.contains("Lean couldn't be judged in 1 of 3 reps."))
        XCTAssertEqual(try JSONDecoder().decode(FormChecks.self, from: JSONEncoder().encode(partial)), partial)
        let legacy = Data(#"{"passed":[],"notJudged":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(FormChecks.self, from: legacy).leanCoverage)

        let clean = AnalysisResult(score: 100, feedback: [], checks: mixed)
        XCTAssertTrue(IssueCoverage.canObserve(.squatDepthTooShallow, in: clean, movement: .squat))
        XCTAssertFalse(IssueCoverage.canObserve(.squatKneeValgus, in: clean, movement: .squat))

        let data = try JSONEncoder().encode(clean)
        XCTAssertEqual(try JSONDecoder().decode(AnalysisResult.self, from: data).checks, mixed)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(old.removeValue(forKey: "checks"))
        XCTAssertNil(try JSONDecoder().decode(AnalysisResult.self, from: JSONSerialization.data(withJSONObject: old)).checks)
    }

    func testTrendsEmptyFaultsRespectActualRecentCheckCoverage() {
        func clip(_ checks: FormChecks?, daysAgo: Int) -> Session {
            Session(movementType: .squat, videoURL: URL(fileURLWithPath: "/tmp/synthetic.mov"),
                    timestamp: Date(timeIntervalSince1970: 1_760_000_000 - Double(daysAgo) * 86_400),
                    analysisResult: AnalysisResult(score: 100, feedback: [], checks: checks),
                    poseData: nil, notes: nil)
        }
        let passed = clip(FormChecks(passed: [.squatKneeValgus], notJudged: []), daysAgo: 0)
        let partial = clip(FormChecks(passed: [.squatKneeValgus],
                                      notJudged: [.squatDepthTooShallow, .squatForwardLean]), daysAgo: 1)
        let unknown = clip(nil, daysAgo: 2)
        let fault = session([.squatForwardLean], score: 75, daysAgo: 1)
        func story(_ clips: [Session], lookback: Int = 10) -> ProgressStory {
            ProgressStory.build(sessions: clips, movement: .squat, lookback: lookback)
        }
        XCTAssertEqual(story([passed]).emptyFaultsMessage, "No faults found in the recorded checks.")
        for clips in [[partial], [unknown], [passed, partial], [passed, unknown]] {
            let result = story(clips)
            XCTAssertTrue(result.faults.isEmpty)
            XCTAssertEqual(result.emptyFaultsMessage, "No tracked faults to show. Not every check was confirmed.")
            XCTAssertEqual(result.latest?.score, 100)
        }
        XCTAssertEqual(story([partial, passed], lookback: 1).emptyFaultsMessage, story([passed]).emptyFaultsMessage)
        XCTAssertNil(story([]).emptyFaultsMessage)
        XCTAssertFalse(story([passed, fault]).faults.isEmpty)
        XCTAssertNil(story([passed, fault]).emptyFaultsMessage)
    }

    func testHistoryCardReportsPassedAndSkippedChecks() {
        func card(_ passed: [MovementIssueKind], _ skipped: [MovementIssueKind]) -> (headline: String, skipped: String?) {
            FormFault.historyCardMessage(in: AnalysisResult(
                score: 100, feedback: [], checks: FormChecks(passed: passed, notJudged: skipped)))
        }
        let partial = card([.squatDepthTooShallow], [.squatForwardLean, .squatKneeValgus])
        XCTAssertEqual(partial.headline, "1 check passed")
        XCTAssertEqual(partial.skipped, "2 checks couldn't be judged.")

        let noneJudged = card([], [.squatKneeValgus])
        XCTAssertEqual(noneJudged.headline, "No faults seen")
        XCTAssertEqual(noneJudged.skipped, "1 check couldn't be judged.")

        let complete = card([.squatDepthTooShallow, .squatForwardLean], [])
        XCTAssertEqual(complete.headline, "2 checks passed")
        XCTAssertNil(complete.skipped)
    }

    func testHistoryCardPreservesFaultsFilmingAdviceAndLegacyFallbacks() {
        let checks = FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatKneeValgus])
        for kind in [MovementIssueKind.squatForwardLean, .squatCameraAngleLimited] {
            let result = AnalysisResult(score: 80, feedback: [item(kind)], checks: checks)
            let card = FormFault.historyCardMessage(in: result)
            XCTAssertEqual(card.headline, CoachLines.lines(for: kind)?.fault)
            XCTAssertNil(card.skipped)
        }
        XCTAssertEqual(FormFault.historyCardMessage(in: AnalysisResult(score: 100, feedback: [])).headline, "Looked good")
        XCTAssertEqual(FormFault.historyCardMessage(in: nil).headline, "Not reviewed yet")
    }

    func testScoreCardGradeUsesJudgedChecksWithoutChangingScore() {
        func result(passed: [MovementIssueKind], skipped: [MovementIssueKind],
                    feedback: [FormFeedback] = []) -> AnalysisResult {
            AnalysisResult(score: 100, feedback: feedback, checks: FormChecks(passed: passed, notJudged: skipped))
        }
        let limited = result(passed: [.squatKneeValgus],
                             skipped: [.squatDepthTooShallow, .squatIncompleteROM, .squatForwardLean])
        XCTAssertEqual(limited.reliableScore, 100)
        XCTAssertNil(ShareWording.scoreCardGrade(in: limited))
        for checks in [nil, FormChecks()] as [FormChecks?] {
            XCTAssertNil(ShareWording.scoreCardGrade(in: AnalysisResult(score: 100, feedback: [], checks: checks)))
        }
        let tie = result(passed: [.squatDepthTooShallow], skipped: [.squatKneeValgus])
        XCTAssertEqual(ShareWording.scoreCardGrade(in: tie), "ELITE FORM")
        let partialLean = AnalysisResult(score: 80, feedback: [],
            checks: FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatForwardLean],
                               leanCoverage: .init(judged: 1, total: 6)))
        XCTAssertEqual(ShareWording.scoreCardGrade(in: partialLean), "SOLID FORM", "Count checks, not reps")
        let majority = result(passed: [.squatKneeValgus, .squatDepthTooShallow], skipped: [.squatForwardLean])
        XCTAssertEqual(ShareWording.scoreCardGrade(in: majority), "ELITE FORM")
        XCTAssertEqual(ShareWording.scoreCardGrade(in: result(passed: [.squatForwardLean], skipped: [])), "ELITE FORM")
        // A fault is a judged check, but repeating it does not increase the number judged.
        let fault = item(.squatIncompleteROM)
        let faultTie = result(passed: [], skipped: [.squatKneeValgus], feedback: [fault])
        XCTAssertEqual(ShareWording.scoreCardGrade(in: faultTie), "ELITE FORM")
        let repeated = result(passed: [], skipped: [.squatKneeValgus, .squatForwardLean], feedback: [fault, fault])
        XCTAssertNil(ShareWording.scoreCardGrade(in: repeated))
        let noScore = result(passed: [.squatKneeValgus], skipped: [], feedback: [item(.squatCaptureQualityLimited, .critical)])
        XCTAssertNil(ShareWording.scoreCardGrade(in: noScore))
    }

    func testReviewRepCountMatchesJudgedCoverage() {
        let partial = FormChecks(passed: [.squatKneeValgus],
            notJudged: [.squatDepthTooShallow, .squatForwardLean, .squatIncompleteROM])
        let adequate = FormChecks(passed: [.squatKneeValgus], notJudged: [.squatForwardLean])
        let complete = FormChecks(passed: [.squatKneeValgus], notJudged: [])
        func rep(_ checks: FormChecks?, total: Int = 3, good: Int = 3, feedback: [FormFeedback] = []) -> AnalysisResult {
            AnalysisResult(score: 100, feedback: feedback,
                analysisSummary: AnalysisSummary(unitKind: .rep, totalUnits: total, goodUnits: good,
                    unitsNeedingAttention: total - good, warningEvents: 0), checks: checks)
        }
        for checks in [partial, nil, FormChecks()] as [FormChecks?] {
            let clip = rep(checks)
            XCTAssertEqual(clip.reliableScore, 100)
            XCTAssertEqual(ShareWording.reviewCountText(in: clip), "3 reps")
            XCTAssertNil(ShareWording.count(in: clip)?.clean)
        }
        XCTAssertEqual(ShareWording.reviewCountText(in: rep(nil, total: 1, good: 1)), "1 rep")
        for checks in [adequate, complete] {
            XCTAssertEqual(ShareWording.reviewCountText(in: rep(checks, good: 2)), "2 of 3 reps looked good")
        }
        XCTAssertNil(ShareWording.reviewCountText(in: rep(complete, feedback: [item(.squatCaptureQualityLimited, .critical)])))
        XCTAssertNil(ShareWording.reviewCountText(in: rep(complete, total: 0, good: 0)))
    }

    func testReviewUnitCountPreservesStrikeDisclosureAndOmitsSegments() {
        let strikes = AnalysisSummary(unitKind: .strike, totalUnits: 5, goodUnits: 2,
            unitsNeedingAttention: 1, warningEvents: 1, uncheckedUnits: 2)
        let clip = AnalysisResult(score: 85, feedback: [], analysisSummary: strikes)
        XCTAssertEqual(ShareWording.reviewCountText(in: clip), "2 of 5 strikes looked good. 2 not fully checked.")
        let run = AnalysisSummary(unitKind: .attempt, totalUnits: 1, goodUnits: 1,
            unitsNeedingAttention: 0, warningEvents: 0)
        XCTAssertNil(ShareWording.reviewCountText(in: AnalysisResult(score: 100, feedback: [], analysisSummary: run)))
    }

    func testSharedCountsAndHighlightFallbackRespectCheckCoverage() {
        func result(_ kind: AnalysisUnitKind?, _ checks: FormChecks?, total: Int = 3) -> AnalysisResult {
            let summary = kind.map { AnalysisSummary(unitKind: $0, totalUnits: total, goodUnits: total,
                                                     unitsNeedingAttention: 0, warningEvents: 0) }
            return AnalysisResult(score: 100, feedback: [], analysisSummary: summary, checks: checks)
        }
        let limited = FormChecks(passed: [.squatKneeValgus],
                                 notJudged: [.squatDepthTooShallow, .squatForwardLean, .squatIncompleteROM])
        for checks in [limited, nil, FormChecks()] as [FormChecks?] {
            let squat = result(.rep, checks)
            XCTAssertEqual(squat.reliableScore, 100)
            let count = ShareWording.count(in: squat)
            XCTAssertEqual(count?.total, 3)
            XCTAssertEqual(count?.text, "3 REPS")
            XCTAssertNil(count?.clean)
            XCTAssertEqual(ShareWording.highlightSummary(in: squat), "3 REPS")
            XCTAssertEqual(ShareWording.highlightSummary(in: result(nil, checks)), "FORM CLIP")
            XCTAssertEqual(ShareWording.count(in: result(.strike, checks, total: 1))?.text, "1 STRIKE")
            XCTAssertNil(ShareWording.count(in: result(.strike, checks, total: 1))?.clean)
            XCTAssertEqual(ShareWording.count(in: result(.attempt, checks))?.text, "3 SEGMENTS")
        }
        for checks in [FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatKneeValgus]),
                       FormChecks(passed: [.squatDepthTooShallow, .squatForwardLean], notJudged: [.squatKneeValgus])] {
            let squat = result(.rep, checks)
            XCTAssertEqual(ShareWording.count(in: squat)?.clean, 3)
            XCTAssertEqual(ShareWording.highlightSummary(in: squat), "3/3 GOOD")
            XCTAssertEqual(ShareWording.highlightSummary(in: result(.attempt, checks)), "3/3 CLEAN")
            XCTAssertEqual(ShareWording.highlightSummary(in: result(.strike, checks)), "3 STRIKES")
            XCTAssertEqual(ShareWording.highlightSummary(in: result(nil, checks)), "ELITE FORM")
        }
    }

    func testShareScoreCardReportsSkippedChecksInsteadOfClean() {
        let cases: [(FormChecks, String, String)] = [
            (FormChecks(passed: [.squatKneeValgus], notJudged: [.squatDepthTooShallow, .squatIncompleteROM, .squatForwardLean]),
             "1 check passed", "3 checks couldn't be judged."),
            (FormChecks(notJudged: [.squatKneeValgus]), "No faults seen", "1 check couldn't be judged."),
            (FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatForwardLean],
                        leanCoverage: .init(judged: 2, total: 3)),
             "1 check passed", "1 check couldn't be judged. Lean couldn't be judged in 1 of 3 reps.")
        ]
        for (checks, expectedHeadline, expectedDetail) in cases {
            let result = AnalysisResult(score: 100, feedback: [], checks: checks)
            guard case let .limited(headline, detail) = ShareWording.scoreCardTakeaway(in: result) else {
                XCTFail("Skipped checks must not produce the clean share-card takeaway")
                continue
            }
            XCTAssertEqual(headline, expectedHeadline)
            XCTAssertEqual(detail, expectedDetail)
        }
    }

    func testShareScoreCardPreservesFaultsAndFullyAssessedCleanResults() {
        let checks = FormChecks(passed: [.squatDepthTooShallow], notJudged: [.squatKneeValgus])
        let fault = AnalysisResult(score: 80, feedback: [item(.squatForwardLean)], checks: checks)
        guard case let .faults(faults) = ShareWording.scoreCardTakeaway(in: fault) else {
            XCTFail("An actual fault still comes first")
            return
        }
        XCTAssertEqual(faults.map(\.kind), [.squatForwardLean])

        let complete = AnalysisResult(score: 100, feedback: [],
                                      checks: FormChecks(passed: [.squatDepthTooShallow, .squatForwardLean]))
        guard case .clean = ShareWording.scoreCardTakeaway(in: complete) else {
            XCTFail("A fully assessed clean result should retain its clean takeaway")
            return
        }
    }

    func testShareScoreCardDoesNotTreatUnknownCoverageOrCameraWarningAsClean() {
        for checks in [nil, FormChecks()] as [FormChecks?] {
            let legacy = AnalysisResult(score: 100, feedback: [], checks: checks)
            guard case let .limited(headline, detail) = ShareWording.scoreCardTakeaway(in: legacy) else {
                XCTFail("Unknown coverage must not be presented as clean")
                continue
            }
            XCTAssertEqual(headline, "No faults seen")
            XCTAssertEqual(detail, "Check coverage not recorded.")
        }

        let warning = AnalysisResult(score: 80, feedback: [item(.squatCameraAngleLimited)],
                                     checks: FormChecks(passed: [.squatKneeValgus]))
        guard case let .limited(headline, _) = ShareWording.scoreCardTakeaway(in: warning) else {
            XCTFail("Camera warning should not render a clean takeaway")
            return
        }
        XCTAssertEqual(headline, CoachLines.lines(for: .squatCameraAngleLimited)?.fault)

        let unavailable = AnalysisResult(score: 100, feedback: [
            item(.muayThaiCaptureQualityLimited, .critical)
        ])
        XCTAssertNil(unavailable.reliableScore)
        guard case .limited = ShareWording.scoreCardTakeaway(in: unavailable) else {
            XCTFail("No-score result is not clean")
            return
        }
    }

    // MARK: - Faults

    func testFaultsAreGroupedAndCriticalComesFirst() {
        let result = AnalysisResult(score: 60, feedback: [
            item(.squatDepthTooShallow, at: 2, rep: 1),
            item(.squatDepthTooShallow, at: 6, rep: 2),
            item(.squatKneeValgus, .critical, at: 7, rep: 2),
            item(nil, .good, at: 1),
        ])
        let faults = FormFault.all(in: result)
        XCTAssertEqual(faults.map(\.kind), [.squatKneeValgus, .squatDepthTooShallow])
        XCTAssertEqual(faults[1].moments.map(\.timestamp), [2, 6])
        XCTAssertEqual(faults[1].repNumbers, [1, 2])
    }

    func testCameraWarningIsAClipProblemNotAFault() {
        let result = AnalysisResult(score: 60, feedback: [item(.squatCameraAngleLimited)])
        XCTAssertTrue(FormFault.all(in: result).isEmpty)
        XCTAssertNotNil(FormFault.clipProblem(in: result))
    }

    func testTooFarAwayTellsPeopleToMoveCloser() {
        func problem(_ message: String) -> CoachLines? {
            FormFault.clipProblem(in: AnalysisResult(score: 100, feedback: [
                FormFeedback(category: .safety, message: message, severity: .critical, timestamp: 0, issueKind: .muayThaiCaptureQualityLimited),
            ]))
        }
        XCTAssertEqual(problem("Detection failed (\(MuayThaiAnalyzer.tooFarAwayReason)).")?.action, "Move closer")
        XCTAssertEqual(problem("Detection failed (the body was lost in too many frames).")?.action, "Film again")
    }

    func testDepthMarkUsesTheSideFacingTheCamera() {
        let mark = FaultMark(moment: item(.squatDepthTooShallow), nearSide: .right)
        XCTAssertEqual(mark, FaultMark(joints: [.rightHip], level: .rightKnee))
    }

    // MARK: - Progress

    func testHeadlineComparesFirstAndLatest() {
        let up = ProgressStory.build(
            sessions: [session([], score: 81, daysAgo: 0), session([], score: 70, daysAgo: 9)], movement: .squat)
        XCTAssertTrue(up.headline().hasPrefix("Up 11 since"), up.headline())
        let one = ProgressStory.build(sessions: [session([], score: 81, daysAgo: 0)], movement: .squat)
        XCTAssertEqual(one.headline(), "First clip is in")
        XCTAssertEqual(ProgressStory.build(sessions: [], movement: .squat).headline(), "Nothing to compare yet")
    }

    func testTwoPointsEitherWayIsSteady() {
        for (latest, prefix) in [(62.0, "Steady"), (66, "Steady"), (61, "Down 3"), (67, "Up 3")] {
            let story = ProgressStory.build(
                sessions: [session([], score: latest, daysAgo: 0), session([], score: 64, daysAgo: 9)], movement: .squat)
            XCTAssertTrue(story.headline().hasPrefix("\(prefix) since"), "64 to \(latest): \(story.headline())")
        }
    }

    func testSkippedJabChecksDoNotCountAsClean() {
        func jabs(_ feedback: [FormFeedback], unchecked: Int, daysAgo: Double) -> Session {
            let summary = AnalysisSummary(
                unitKind: .strike, totalUnits: 10, goodUnits: 10 - unchecked, unitsNeedingAttention: 0,
                warningEvents: feedback.count, uncheckedUnits: unchecked)
            return Session(
                movementType: .muayThai,
                videoURL: URL(fileURLWithPath: "/dev/null"),
                timestamp: Date(timeIntervalSince1970: 1_760_000_000 - daysAgo * 86_400),
                analysisResult: AnalysisResult(score: 90, feedback: feedback, analysisSummary: summary,
                                               checks: feedback.isEmpty ? FormChecks(passed: [.muayThaiJabPoorRetraction]) : nil))
        }
        let quick = jabs([], unchecked: 9, daysAgo: 0)
        let clean = jabs([], unchecked: 0, daysAgo: 1)
        let slow = jabs([item(.muayThaiJabPoorRetraction, at: 1)], unchecked: 0, daysAgo: 2)
        let kind = MovementIssueKind.muayThaiJabPoorRetraction

        XCTAssertEqual(
            IssueCoverage.observableSessions(for: kind, in: [quick, clean, slow]).map(\.id), [clean.id, slow.id])
        let row = ProgressStory.build(sessions: [quick, clean, slow], movement: .muayThai).faults.first { $0.kind == kind }
        XCTAssertEqual(row?.status, .fixed(cleanSessions: 1))
        XCTAssertEqual(row?.detail, "Not seen in last checked clip")

        let slowAndQuick = jabs([item(kind, at: 1)], unchecked: 4, daysAgo: 0)
        XCTAssertEqual(
            IssueCoverage.observableSessions(for: kind, in: [slowAndQuick]).count, 1, "A fault that was seen always counts")
    }

    func testMuayThaiCoverageRequiresEvidenceForTheSameFault() {
        let kind = MovementIssueKind.muayThaiJabRearHandDropping
        func clip(_ technique: MuayThaiTechnique?, daysAgo: Double, checks: FormChecks?,
                  feedback: [FormFeedback] = [], unchecked: Int = 0) -> Session {
            Session(
                movementType: .muayThai, technique: technique,
                videoURL: URL(fileURLWithPath: "/dev/null"),
                timestamp: Date(timeIntervalSince1970: 1_760_000_000 - daysAgo * 86_400),
                analysisResult: AnalysisResult(score: 90, feedback: feedback,
                    analysisSummary: AnalysisSummary(unitKind: .strike, totalUnits: 10, goodUnits: 10 - unchecked,
                        unitsNeedingAttention: 0, warningEvents: feedback.count, uncheckedUnits: unchecked),
                    detectedCombination: technique == nil ? [.jab, .cross] : nil,
                    checks: checks))
        }

        let fault = clip(.jab, daysAgo: 6, checks: nil, feedback: [item(kind)])
        let kick = clip(.roundhouseKick, daysAgo: 5, checks: FormChecks(notJudged: [.muayThaiRoundhouseNoSupportFootPivot]))
        let legacyJab = clip(.jab, daysAgo: 4, checks: nil)
        let mixed = clip(nil, daysAgo: 3, checks: FormChecks(passed: [.muayThaiCrossNoHipRotation]))
        let empty = clip(nil, daysAgo: 2, checks: FormChecks())
        let skipped = clip(nil, daysAgo: 1, checks: FormChecks(passed: [kind], notJudged: [kind]))
        let unknown = [skipped, empty, mixed, legacyJab, kick]

        for session in unknown {
            XCTAssertFalse(IssueCoverage.canObserve(kind, in: session.analysisResult!, movement: .muayThai),
                           "No applicable clean evidence in \(session.displayName)")
        }
        let history = unknown + [fault]
        XCTAssertEqual(IssueCoverage.observableSessions(for: kind, in: history).map(\.id), [fault.id])
        let rowBefore = ProgressStory.build(sessions: history, movement: .muayThai).faults.first { $0.kind == kind }
        XCTAssertEqual(rowBefore?.status, .active)

        // Actual warning/critical evidence counts even when other attempts were skipped.
        let mixedFault = clip(nil, daysAgo: 0, checks: FormChecks(notJudged: [kind]),
                              feedback: [item(kind, .critical)], unchecked: 4)
        XCTAssertTrue(IssueCoverage.canObserve(kind, in: mixedFault.analysisResult!, movement: .muayThai))
        XCTAssertEqual(IssueCoverage.observableSessions(for: kind, in: [mixedFault]).map(\.id), [mixedFault.id])
        let unreadable = clip(nil, daysAgo: 0, checks: FormChecks(passed: [kind]),
                              feedback: [item(kind), item(.muayThaiCaptureQualityLimited, .critical)])
        XCTAssertFalse(IssueCoverage.canObserve(kind, in: unreadable.analysisResult!, movement: .muayThai))
        XCTAssertTrue(IssueCoverage.observableSessions(for: kind, in: [unreadable]).isEmpty)

        let clean = clip(.jab, daysAgo: 0, checks: FormChecks(passed: [kind]))
        let assessedMixed = clip(nil, daysAgo: -1,
                                checks: FormChecks(passed: [kind], notJudged: [.muayThaiCrossRearHeelNotPivoting]))
        XCTAssertTrue(IssueCoverage.canObserve(kind, in: assessedMixed.analysisResult!, movement: .muayThai))
        let rowAfter = ProgressStory.build(sessions: [clean] + history, movement: .muayThai).faults.first { $0.kind == kind }
        XCTAssertEqual(rowAfter?.status, .fixed(cleanSessions: 1))
        XCTAssertEqual(rowAfter?.detail, "Not seen in last checked clip")
        let laterSkip = clip(.roundhouseKick, daysAgo: -2,
                             checks: FormChecks(notJudged: [.muayThaiRoundhouseNoSupportFootPivot]))
        let betweenSkip = clip(nil, daysAgo: -0.5, checks: FormChecks())
        let separatedHistory = [laterSkip, assessedMixed, betweenSkip, clean] + history
        let rowAfterMixed = ProgressStory.build(sessions: separatedHistory, movement: .muayThai).faults.first { $0.kind == kind }
        XCTAssertEqual(rowAfterMixed?.status, .fixed(cleanSessions: 2))
        XCTAssertEqual(rowAfterMixed?.detail, "Not seen in last 2 checked clips")
        XCTAssertEqual(rowAfterMixed?.count, rowAfter?.count)
        let recurrence = clip(.jab, daysAgo: -3, checks: nil, feedback: [item(kind)])
        let rowAfterRecurrence = ProgressStory.build(sessions: [recurrence] + separatedHistory, movement: .muayThai).faults.first { $0.kind == kind }
        XCTAssertEqual(rowAfterRecurrence?.status, .active)
        XCTAssertEqual(rowAfterRecurrence?.detail, rowAfterRecurrence?.lines.cue)
    }

    func testMuayThaiCoverageStillAllowsPersonalBestButNotFalseResolution() throws {
        let kind = MovementIssueKind.muayThaiJabRearHandDropping
        func clip(_ technique: MuayThaiTechnique, daysAgo: Double, score: Double,
                  feedback: [FormFeedback] = [], checks: FormChecks? = nil) -> Session {
            Session(movementType: .muayThai, technique: technique, videoURL: URL(fileURLWithPath: "/dev/null"),
                    timestamp: Date(timeIntervalSince1970: 1_760_000_000 - daysAgo * 86_400),
                    analysisResult: AnalysisResult(score: score, feedback: feedback, checks: checks))
        }

        let prior = clip(.jab, daysAgo: 4, score: 70, feedback: [item(kind)])
        let second = clip(.jab, daysAgo: 3, score: 75, feedback: [item(kind)])
        let kick = clip(.roundhouseKick, daysAgo: 2, score: 99, checks: FormChecks(notJudged: [.muayThaiRoundhouseNoHipTurnover]))
        let legacy = clip(.jab, daysAgo: 1, score: 91)
        let history = [legacy, kick, second, prior]
        let comparison = try XCTUnwrap(AthleteMemoryEngine.compareSession(kick, against: [kick, second, prior]))
        XCTAssertTrue(comparison.isNewPersonalBest, "Muay Thai scoring remains separate from squat depth coverage")
        XCTAssertFalse(comparison.resolvedIssues.contains(kind))
        let legacyComparison = try XCTUnwrap(AthleteMemoryEngine.compareSession(legacy, against: history))
        XCTAssertFalse(legacyComparison.resolvedIssues.contains(kind))
        let cue = AthleteMemoryEngine.evaluateCueEffectiveness(from: history, movement: .muayThai)
        XCTAssertNotEqual(cue.status, .working, "Unassessed clips must not count as proof a cue works")
        let trend = TrendsInsightsEngine.buildSnapshot(sessions: history, movement: .muayThai)
        XCTAssertNotEqual(trend.troubleAreas.first(where: { $0.issueKind == kind })?.direction, .improving)

        let clean = clip(.jab, daysAgo: 0, score: 100, checks: FormChecks(passed: [kind]))
        let assessed = try XCTUnwrap(AthleteMemoryEngine.compareSession(clean, against: [clean] + history))
        XCTAssertEqual(assessed.resolvedIssues, [kind])
    }

    // MARK: - Timeline

    func testClockRepTimesStartAtTheFirstPose() throws {
        let start = 1_760_000_000.0
        let rep = SquatRep(
            repNumber: 1, startFrame: 0, endFrame: 60, startTime: start + 1, endTime: start + 3,
            isFullRep: true, bottomFrame: 30, bottomTime: start + 2, reachedDepth: true, returnedToStart: true
        )
        let timeline = ReviewTimeline(
            result: AnalysisResult(score: 80, feedback: [], reps: [rep]),
            firstPose: Date(timeIntervalSince1970: start),
            offset: 0.5
        )
        let shown = try XCTUnwrap(timeline.reps.first)
        XCTAssertEqual(shown.start, 1.5, accuracy: 0.001)
        XCTAssertEqual(shown.end, 3.5, accuracy: 0.001)

        let span = timeline.span(around: item(.squatDepthTooShallow, at: 2))
        XCTAssertEqual(span.start, 1.5, accuracy: 0.001)
        XCTAssertEqual(span.end, 3.5, accuracy: 0.001)
    }

    func testSpanWithoutRepsIsTheSecondsAroundTheFault() {
        let span = ReviewTimeline(result: nil, firstPose: nil, offset: 0).span(around: item(nil, at: 1))
        XCTAssertEqual(span.start, 0)
        XCTAssertEqual(span.end, 2)
    }

    // MARK: - Framing and motion

    func testFramingAlwaysCoversTheContainer() {
        let container = CGSize(width: 350, height: 500)
        for body in [nil, CGRect(x: 0, y: 0, width: 0.1, height: 0.2), CGRect(x: 0.9, y: 0.7, width: 0.1, height: 0.3)] {
            let frame = ClipFraming.frame(picture: CGSize(width: 1080, height: 1920), body: body, container: container)
            XCTAssertLessThanOrEqual(frame.minX, 0.01)
            XCTAssertLessThanOrEqual(frame.minY, 0.01)
            XCTAssertGreaterThanOrEqual(frame.maxX, container.width - 0.01)
            XCTAssertGreaterThanOrEqual(frame.maxY, container.height - 0.01)
        }
    }

    func testFramingKeepsAWideBodyInView() {
        let body = CGRect(x: 0.1, y: 0.5, width: 0.7, height: 0.25)
        let container = CGSize(width: 169, height: 232)
        let frame = ClipFraming.frame(
            picture: CGSize(width: 1080, height: 1920), body: body, container: container, bodyHeight: 0.78)
        XCTAssertGreaterThanOrEqual(frame.minX + body.minX * frame.width, 0)
        XCTAssertLessThanOrEqual(frame.minX + body.maxX * frame.width, container.width)
    }

    func testWaveIsLowestAtTheBottomOfTheSquat() throws {
        // Hips go from 0.6 of the picture's height down to 0.4 and back, over two seconds.
        let poses = (0...60).map { index -> PoseDetectionResult in
            let time = Double(index) / 30
            let date = Date(timeIntervalSince1970: 1_760_000_000 + time)
            let y = 0.5 + 0.1 * cos(time * .pi)
            let hips = ["leftHip", "rightHip"].map {
                PoseKeypoint(name: $0, position: CGPoint(x: 0.5, y: y), confidence: 0.9, timestamp: date)
            }
            return PoseDetectionResult(keypoints: hips, frameIndex: index, timestamp: date)
        }
        let track = PoseTrack(poses: poses, isRecordedLive: false, duration: 2)
        let wave = ClipMotion.wave(track: track, movement: .squat, isRecordedLive: false, duration: 2, count: 41)
        XCTAssertEqual(wave.count, 41)
        XCTAssertEqual(Double(try XCTUnwrap(wave.indices.min { wave[$0] < wave[$1] })), 20, accuracy: 2)
        let bottom = try XCTUnwrap(ClipMotion.keyMoment(track: track, movement: .squat, isRecordedLive: false))
        XCTAssertEqual(bottom, 1, accuracy: 0.05)
    }

    func testAnalysisErrorsNameBodyPartsInPlainWords() {
        XCTAssertEqual(
            AnalysisError.missingKeypoints(missing: ["leftHip", "rightHip", "leftKnee", "rightAnkle"]).localizedDescription,
            "Your hips, knees and feet can't be seen. Film your whole body, head to feet."
        )
        XCTAssertEqual(
            AnalysisError.missingKeypoints(missing: []).localizedDescription,
            "Part of your body can't be seen. Film your whole body, head to feet."
        )
    }
}
