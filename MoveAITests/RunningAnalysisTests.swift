import XCTest
import CoreGraphics
@testable import MoveAI

final class RunningAnalysisTests: XCTestCase {
    func testAnalyzeRunningProducesLowCadenceIssueWithStructuredMetric() async throws {
        let service = PoseBasedAnalysisService()
        let poses = makeRunningPoses(frameCount: 90)
        let recording = MovementRecording(
            movementType: .running,
            videoURL: URL(fileURLWithPath: "/tmp/running.mov"),
            duration: 3.0,
            poseData: poses
        )

        let result = try await service.analyzeMovement(recording)

        XCTAssertFalse(result.feedback.isEmpty)
        let lowCadence = result.feedback.first { $0.issueKind == .runningLowCadence }
        XCTAssertNotNil(lowCadence)
        XCTAssertEqual(lowCadence?.metrics?.first?.kind, .runningCadenceSpm)
        XCTAssertEqual(lowCadence?.metrics?.first?.unit, .count)

        // Each of the five checks is a fault, passed or not judged, and only one of them.
        let checks = try XCTUnwrap(result.checks)
        let faults = result.feedback.filter { $0.severity == .warning }.compactMap(\.issueKind)
        let all = checks.passed + checks.notJudged + faults
        XCTAssertEqual(all.count, 5)
        XCTAssertEqual(Set(all).count, 5)
    }

    func testAnalyzeRunningFallsBackToCaptureQualityIssueWhenPoseCoverageIsLow() async throws {
        let service = PoseBasedAnalysisService()
        let poses = (0..<20).map { frame in
            PoseDetectionResult(
                keypoints: [],
                frameIndex: frame,
                timestamp: Date(timeIntervalSince1970: Double(frame) / 30.0)
            )
        }

        let recording = MovementRecording(
            movementType: .running,
            videoURL: URL(fileURLWithPath: "/tmp/running-low-coverage.mov"),
            duration: 1.0,
            poseData: poses
        )

        let result = try await service.analyzeMovement(recording)
        XCTAssertTrue(result.feedback.contains { $0.issueKind == .runningCaptureQualityLimited })
        XCTAssertNil(result.reliableScore, "Nobody could be seen, so there is nothing to score")
    }

    func testUnreadableClipSavedByAnOlderVersionHasNoScore() {
        let old = FormFeedback(
            category: .safety, message: "Running capture quality limited", severity: .warning,
            timestamp: 0, issueKind: .runningCaptureQualityLimited
        )
        XCTAssertNil(AnalysisResult(score: 62, feedback: [old]).reliableScore)
    }


    func testPartialBodyWithNoMeasurableGaitChecksHasNoScore() async throws {
        let poses = makeRunningPoses(frameCount: 90).map { pose in
            PoseDetectionResult(keypoints: pose.keypoints.filter { $0.name == BodyJoint.nose.rawValue },
                                frameIndex: pose.frameIndex, timestamp: pose.timestamp)
        }
        let recording = MovementRecording(movementType: .running,
                                         videoURL: URL(fileURLWithPath: "/tmp/synthetic-run.mov"),
                                         duration: 3, poseData: poses)
        let result = try await PoseBasedAnalysisService().analyzeMovement(recording)
        XCTAssertNil(result.reliableScore)
        XCTAssertEqual(result.checks?.notJudged.count, 5)
        XCTAssertTrue(result.feedback.contains { $0.issueKind == .runningCaptureQualityLimited })
        XCTAssertFalse(result.feedback.contains { $0.severity == .good || $0.severity == .excellent })
        XCTAssertNotNil(FormFault.clipProblem(in: result))
    }

    func testSavedAllSkippedRunDoesNotCountAsAPerfectScore() throws {
        let skipped: [MovementIssueKind] = [.runningLowCadence, .runningExcessiveForwardLean,
                                             .runningExcessiveVerticalOscillation, .runningAsymmetricStride,
                                             .runningOverstriding]
        let oldPositive = FormFeedback(category: .posture, message: "Running form looked stable in this clip.",
                                       severity: .good, timestamp: 0)
        let old = AnalysisResult(score: 100, feedback: [oldPositive], checks: FormChecks(notJudged: skipped))
        let loaded = try JSONDecoder().decode(AnalysisResult.self, from: JSONEncoder().encode(old))
        let session = Session(movementType: .running, videoURL: URL(fileURLWithPath: "/tmp/old-run.mov"),
                              analysisResult: loaded)
        XCTAssertNil(session.score)
        XCTAssertNotNil(FormFault.clipProblem(in: loaded))
        XCTAssertNil(FormFault.checksSummary(in: loaded))
        XCTAssertEqual(loaded.score, 100, "Keep the original diagnostic value on disk.")

        // Unknown metadata is not proof of failed tracking. Measured results still count.
        XCTAssertEqual(AnalysisResult(score: 91, feedback: [], checks: nil).reliableScore, 91)
        XCTAssertEqual(AnalysisResult(score: 91, feedback: [], checks: FormChecks()).reliableScore, 91)
        XCTAssertEqual(try analyzeRunner(aspect: 1, lean: 5).reliableScore, 100)
        XCTAssertEqual(try analyzeRunner(aspect: 1, lean: 25).reliableScore, 88)
    }

    func testChecksDoNotDependOnTheShapeOfTheVideo() throws {
        for lean in [5.0, 13, 25] {
            for aspect in [9.0 / 16, 1, 16.0 / 9] {
                let result = try analyzeRunner(aspect: aspect, lean: lean)
                let faults = result.feedback.filter { $0.severity == .warning }
                XCTAssertEqual(faults.compactMap(\.issueKind), lean > 20 ? [.runningExcessiveForwardLean] : [], "lean \(lean), shape \(aspect)")
                if let measured = faults.first?.metrics?.first?.value {
                    XCTAssertEqual(measured, lean, accuracy: 0.5)
                }
            }
        }
    }

    func testUnevenStrideIsFoundWhenTheRunnerCrossesThePicture() throws {
        for travel in [0, 1.2] {
            let uneven = try analyzeRunner(aspect: 16.0 / 9, lean: 5, rightSwing: 0.06, travel: travel)
            XCTAssertTrue(uneven.feedback.contains { $0.issueKind == .runningAsymmetricStride }, "travel \(travel)")
            let even = try analyzeRunner(aspect: 16.0 / 9, lean: 5, travel: travel)
            XCTAssertFalse(even.feedback.contains { $0.issueKind == .runningAsymmetricStride }, "travel \(travel)")
        }
    }

    func testCadenceIgnoresUntrackedFeetRatherThanCallingTheRunnerSlow() throws {
        for hidden in [0..<45, 105..<150, 45..<90] {
            let result = try analyzeRunner(aspect: 1, lean: 5, hideAnkles: { hidden.contains($0) })
            XCTAssertFalse(result.feedback.contains { $0.issueKind == .runningLowCadence })
            XCTAssertTrue(result.checks?.passed.contains(.runningLowCadence) == true)
        }
        // The fallback reader may omit failed frames entirely instead of returning empty points.
        let missing = try analyzeRunner(aspect: 1, lean: 5, omitFrame: { (45..<90).contains($0) })
        XCTAssertTrue(missing.checks?.passed.contains(.runningLowCadence) == true)
    }

    func testCadenceDoesNotInferStepsBetweenSeparatedObservations() throws {
        // Each visible burst is too short to contain two crossings; opposite ankle
        // positions on either side of a gap are not evidence of a measured step.
        let result = try analyzeRunner(aspect: 1, lean: 5, hideAnkles: { $0 % 15 >= 8 })
        XCTAssertTrue(result.checks?.notJudged.contains(.runningLowCadence) == true)
        XCTAssertFalse(result.feedback.contains { $0.issueKind == .runningLowCadence })
    }

    func testCadenceIsMeasuredWhenAFootIsHiddenAsTheLegsCross() throws {
        // Side on, one leg covers the other for a moment in every step.
        for (cadence, isSlow) in [(176.0, false), (120.0, true)] {
            for missing in 1...3 {
                let result = try analyzeRunner(aspect: 1, lean: 5, cadence: cadence, hideAnkles: { frame in
                    let steps = cadence / 60 * Double(frame) / 30
                    let framesFromCrossing = abs(steps - steps.rounded()) * 30 * 60 / cadence
                    return framesFromCrossing < Double(missing) / 2
                })
                let label = "\(cadence) steps, \(missing) frames hidden"
                XCTAssertFalse(result.checks?.notJudged.contains(.runningLowCadence) == true, label)
                XCTAssertEqual(result.feedback.contains { $0.issueKind == .runningLowCadence }, isSlow, label)
            }
        }
    }

    func testSwappedAnkleLabelsDoNotAddSteps() throws {
        // Body tracking sometimes names the left foot right and the other way round, for a few frames.
        for (cadence, isSlow) in [(176.0, false), (140.0, true)] {
            for seed in 1...20 {
                var random = SeededRandom(state: UInt64(seed))
                var swapped = false
                let swaps = (0..<150).map { _ -> Bool in
                    if Double.random(in: 0..<1, using: &random) < 0.15 { swapped.toggle() }
                    return swapped
                }
                let noise = (0..<600).map { _ in Double.random(in: -0.006...0.006, using: &random) }
                let result = try analyzeRunner(aspect: 1, lean: 5, cadence: cadence, swapAnkles: { swaps[$0] },
                                               footLift: 0.06, noise: { noise[$0] })
                let label = "\(cadence) steps, seed \(seed)"
                XCTAssertFalse(result.checks?.notJudged.contains(.runningLowCadence) == true, label)
                let warning = result.feedback.first { $0.issueKind == .runningLowCadence }
                XCTAssertEqual(warning != nil, isSlow, label)
                if let value = warning?.metrics?.first?.value { XCTAssertEqual(value, cadence, accuracy: 4, label) }
            }
        }
    }

    func testBothAnklesOnOneFootDoNotAddOrHideSteps() throws {
        // Seen on a real clip in about one frame in seven, together with swapped labels.
        for (cadence, isSlow) in [(170.0, false), (145.0, true)] {
            for seed in 1...20 {
                var random = SeededRandom(state: UInt64(seed))
                var swapped = false
                let swaps = (0..<150).map { _ -> Bool in
                    if Double.random(in: 0..<1, using: &random) < 0.15 { swapped.toggle() }
                    return swapped
                }
                let merged = (0..<150).map { _ in Double.random(in: 0..<1, using: &random) < 0.14 }
                let noise = (0..<600).map { _ in Double.random(in: -0.004...0.004, using: &random) }
                let result = try analyzeRunner(aspect: 1, lean: 5, cadence: cadence, swapAnkles: { swaps[$0] },
                                               mergeAnkles: { merged[$0] }, footLift: 0.06, noise: { noise[$0] })
                let label = "\(cadence) steps, seed \(seed)"
                XCTAssertFalse(result.checks?.notJudged.contains(.runningLowCadence) == true, label)
                let warning = result.feedback.first { $0.issueKind == .runningLowCadence }
                XCTAssertEqual(warning != nil, isSlow, label)
                if let value = warning?.metrics?.first?.value { XCTAssertEqual(value, cadence, accuracy: 4, label) }
            }
        }
    }

    func testCadenceIsNotJudgedFromBehind() throws {
        // The feet stay side by side and only go up and down.
        for seed in 1...10 {
            var random = SeededRandom(state: UInt64(seed))
            let noise = (0..<600).map { _ in Double.random(in: -0.01...0.01, using: &random) }
            // Now and then tracking throws a foot far to one side, which looks like a wide step.
            let stray = (0..<150).map { _ in Double.random(in: 0..<1, using: &random) < 0.05 }
            let result = try analyzeRunner(aspect: 1, lean: 5, footLift: 0.06, fromBehind: true, noise: {
                noise[$0] + ($0 % 4 == 0 && stray[$0 / 4] ? ($0 % 8 == 0 ? 0.15 : -0.15) : 0)
            })
            XCTAssertTrue(result.checks?.notJudged.contains(.runningLowCadence) == true)
        }
    }

    func testSlowCadenceStillWarnsWithAndWithoutMissingFeet() throws {
        for hidden in [0..<0, 0..<45, 50..<80] {
            let result = try analyzeRunner(aspect: 1, lean: 5, cadence: 120, hideAnkles: { hidden.contains($0) })
            let cadence = try XCTUnwrap(result.feedback.first { $0.issueKind == .runningLowCadence }?.metrics?.first?.value)
            XCTAssertEqual(cadence, 120, accuracy: 2)
        }
    }

    func testSlowDriftInThePictureIsNotBounce() throws {
        // Up and down by a quarter of a leg over 20 seconds, as on a treadmill or with a phone that sags.
        let drift: (Double) -> Double = { 0.07 * sin(2 * .pi * $0 / 20) }
        for seconds in [5.0, 50] {
            let drifting = try analyzeRunner(aspect: 9.0 / 16, lean: 5, seconds: seconds, hipShift: drift)
            XCTAssertFalse(drifting.feedback.contains { $0.issueKind == .runningExcessiveVerticalOscillation }, "\(seconds) s")
            XCTAssertTrue(drifting.checks?.passed.contains(.runningExcessiveVerticalOscillation) == true, "\(seconds) s")
        }
    }

    func testRealBounceIsStillFound() throws {
        // The leg is about 0.29, so a bounce of 0.04 each way is a spread of about 0.10 leg lengths.
        for (cadence, seconds) in [(176.0, 5.0), (176, 50), (120, 5)] {
            for drift in [0, 0.07] {
                let result = try analyzeRunner(aspect: 9.0 / 16, lean: 5, cadence: cadence, seconds: seconds, bounce: 0.04,
                                               hipShift: { drift * sin(2 * .pi * $0 / 20) })
                let label = "\(cadence) steps, \(seconds) s, drift \(drift)"
                let warning = result.feedback.first { $0.issueKind == .runningExcessiveVerticalOscillation }
                let value = try XCTUnwrap(warning?.metrics?.first?.value, label)
                XCTAssertEqual(value, 0.098, accuracy: 0.012, label)
            }
        }
    }

    func testBounceIsNotJudgedFromBrokenUpFrames() throws {
        // Half a second seen, half a second hidden: no full second to measure.
        let broken = try analyzeRunner(aspect: 1, lean: 5, omitFrame: { $0 % 30 >= 15 }, bounce: 0.04)
        XCTAssertTrue(broken.checks?.notJudged.contains(.runningExcessiveVerticalOscillation) == true)
        // One long gap leaves enough on both sides.
        let gap = try analyzeRunner(aspect: 1, lean: 5, omitFrame: { (45..<90).contains($0) }, bounce: 0.04)
        XCTAssertTrue(gap.feedback.contains { $0.issueKind == .runningExcessiveVerticalOscillation })
    }

    private func runClip(_ result: AnalysisResult, at time: TimeInterval) -> Session {
        Session(movementType: .running, videoURL: URL(fileURLWithPath: "/dev/null"),
                timestamp: Date(timeIntervalSince1970: time), analysisResult: result)
    }

    func testLosingAnkleTrackingDoesNotMakeTheSameRunARecord() throws {
        let full = try analyzeRunner(aspect: 1, lean: 5, cadence: 120)
        let cropped = try analyzeRunner(aspect: 1, lean: 5, cadence: 120, hideAnkles: { _ in true })
        let earlier = runClip(full, at: 100)
        let later = runClip(cropped, at: 200)
        XCTAssertEqual(earlier.score, 88)
        XCTAssertEqual(later.score, 100) // The one judged check still has a valid individual score.
        XCTAssertTrue(full.feedback.contains { $0.issueKind == .runningLowCadence })
        XCTAssertTrue(cropped.checks?.notJudged.contains(.runningLowCadence) == true)

        let story = ProgressStory.build(sessions: [earlier, later], movement: .running)
        XCTAssertEqual(story.latest?.id, later.id)
        XCTAssertNil(story.first)
        XCTAssertNil(story.change)
        XCTAssertEqual(story.scores, [100])
        XCTAssertEqual(story.headline(), "No comparable run yet")
        XCTAssertTrue(story.faults.contains { $0.kind == .runningLowCadence && $0.isActive })
        XCTAssertNil(AthleteMemoryEngine.compareSession(later, against: [earlier, later]))
        XCTAssertEqual(ProgressStory.build(sessions: [later], movement: .running).headline(), "First clip is in")
    }

    func testRunComparisonFindsEarlierMatchingChecksEvenWhenFaultTurnsIntoPass() throws {
        let slow = runClip(try analyzeRunner(aspect: 1, lean: 5, cadence: 120), at: 100)
        let partial = runClip(try analyzeRunner(aspect: 1, lean: 5, cadence: 120, hideAnkles: { _ in true }), at: 200)
        let faster = runClip(try analyzeRunner(aspect: 1, lean: 5, cadence: 176), at: 300)
        let history = [faster, partial, slow]
        let story = ProgressStory.build(sessions: history, movement: .running)
        XCTAssertEqual(story.scores, [88, 100])
        XCTAssertEqual(story.first?.id, slow.id)
        XCTAssertEqual(story.change, 12)
        let comparison = try XCTUnwrap(AthleteMemoryEngine.compareSession(faster, against: history))
        XCTAssertEqual(comparison.referenceBestSessionId, slow.id)
        XCTAssertTrue(comparison.isNewPersonalBest)
    }

    func testRunComparisonUsesCheckIdentityAndRequiresKnownCoverage() {
        func partial(_ judged: MovementIssueKind, _ value: Double) -> AnalysisResult {
            AnalysisResult(score: value, feedback: [], checks: FormChecks(
                passed: [judged], notJudged: MovementIssueKind.runningGaitChecks.filter { $0 != judged }))
        }
        let clean = runClip(partial(.runningLowCadence, 100), at: 100)
        let same = runClip(partial(.runningLowCadence, 100), at: 200)
        XCTAssertTrue(IssueCoverage.scoresAreComparable(clean, same))
        XCTAssertEqual(AthleteMemoryEngine.compareSession(same, against: [clean])?.isMatchedPersonalBest, true)

        var otherResults = [partial(.runningExcessiveForwardLean, 100)]
        for checks in [nil, FormChecks(), FormChecks(passed: [.runningLowCadence]),
                       FormChecks(passed: [.runningLowCadence], notJudged: MovementIssueKind.runningGaitChecks)] as [FormChecks?] {
            otherResults.append(AnalysisResult(score: 100, feedback: [], checks: checks))
        }
        for other in otherResults {
            let later = runClip(other, at: 300)
            XCTAssertEqual(later.score, 100)
            XCTAssertFalse(IssueCoverage.scoresAreComparable(clean, later))
            XCTAssertFalse(IssueCoverage.scoresAreComparable(later, clean))
            XCTAssertNil(AthleteMemoryEngine.compareSession(later, against: [clean]))
            XCTAssertNil(ProgressStory.build(sessions: [clean, later], movement: .running).change)
        }
    }

    func testRunWithoutARecordedCheckIsNotACleanClip() throws {
        let kind = MovementIssueKind.runningLowCadence
        let fault = runClip(AnalysisResult(score: 88, feedback: [
            FormFeedback(category: .posture, message: "Low cadence", severity: .warning, timestamp: 1, issueKind: kind)]), at: 100)
        let unknown = runClip(AnalysisResult(score: 100, feedback: []), at: 200)
        let partial = runClip(AnalysisResult(score: 100, feedback: [],
            checks: FormChecks(passed: [.runningExcessiveForwardLean])), at: 300)
        let pass = runClip(AnalysisResult(score: 100, feedback: [], checks: FormChecks(passed: [kind])), at: 400)
        let laterUnknown = runClip(AnalysisResult(score: 100, feedback: []), at: 500)
        let again = runClip(fault.analysisResult!, at: 600)
        func row(_ sessions: [Session]) -> ProgressStory.FaultRow? {
            ProgressStory.build(sessions: sessions, movement: .running).faults.first { $0.kind == kind }
        }

        XCTAssertEqual(row([fault, unknown, partial])?.status, .active, "No record of the check is not a pass")
        XCTAssertEqual(row([fault, unknown, partial, pass, laterUnknown])?.status, .fixed(cleanSessions: 1))
        XCTAssertEqual(row([fault, pass, laterUnknown, again])?.status, .active)
        XCTAssertEqual(IssueCoverage.observableSessions(for: kind, in: [fault, unknown, partial, pass]).map(\.id), [fault.id, pass.id])
        XCTAssertEqual(unknown.score, 100)
    }

    /// Five seconds of one made-up runner, side on, placed in a picture of the given width / height.
    private func analyzeRunner(
        aspect: Double, lean: Double, rightSwing: Double = 0.12, travel: Double = 0,
        cadence: Double = 176, hideAnkles: (Int) -> Bool = { _ in false }, omitFrame: (Int) -> Bool = { _ in false },
        swapAnkles: (Int) -> Bool = { _ in false }, mergeAnkles: (Int) -> Bool = { _ in false }, footLift: Double = 0, fromBehind: Bool = false,
        noise: (Int) -> Double = { _ in 0 }, seconds: Double = 5, bounce: Double = 0.004, hipShift: (Double) -> Double = { _ in 0 }
    ) throws -> AnalysisResult {
        let poses = (0..<Int(seconds * 30)).filter { !omitFrame($0) }.map { frame -> PoseDetectionResult in
            let t = Double(frame) / 30
            let timestamp = Date(timeIntervalSince1970: t)
            let phase = 2 * Double.pi * (cadence / 120) * t
            let hipX = aspect / 2 + travel * (t / 5 - 0.5)
            let rise = hipShift(t)
            let bounce = bounce * sin(2 * phase) + rise
            let shoulderX = 0.2 * sin(lean * .pi / 180)
            let shoulderY = 0.5 + 0.2 * cos(lean * .pi / 180) + bounce
            let left = 0.12 * sin(phase)
            let right = -rightSwing * sin(phase)
            // The foot swinging forward is off the ground, the other one is on it.
            let lift = footLift * cos(phase)
            var feet = [
                (x: (fromBehind ? -0.02 : left) + noise(4 * frame), y: 0.22 + rise + max(0, lift) + noise(4 * frame + 1)),
                (x: (fromBehind ? 0.02 : right) + noise(4 * frame + 2), y: 0.22 + rise + max(0, -lift) + noise(4 * frame + 3)),
            ]
            if swapAnkles(frame) { feet.swapAt(0, 1) }
            if mergeAnkles(frame) { feet[1] = (feet[0].x + 0.002, feet[0].y) }
            func at(_ joint: BodyJoint, _ x: Double, _ y: Double) -> PoseKeypoint {
                kp(joint, x: (hipX + x) / aspect, y: y, timestamp: timestamp)
            }
            return PoseDetectionResult(
                keypoints: [
                    at(.leftShoulder, shoulderX - 0.01, shoulderY), at(.rightShoulder, shoulderX + 0.01, shoulderY),
                    at(.leftHip, -0.01, 0.5 + bounce), at(.rightHip, 0.01, 0.5 + bounce),
                    at(.leftKnee, 0.4 * left, 0.36 + bounce), at(.rightKnee, 0.4 * right, 0.36 + bounce),
                    at(.leftAnkle, feet[0].x, feet[0].y), at(.rightAnkle, feet[1].x, feet[1].y),
                ].filter { !hideAnkles(frame) || ($0.name != BodyJoint.leftAnkle.rawValue && $0.name != BodyJoint.rightAnkle.rawValue) },
                frameIndex: frame,
                timestamp: timestamp
            )
        }
        let recording = MovementRecording(
            movementType: .running, videoURL: URL(fileURLWithPath: "/tmp/runner.mov"), duration: seconds, poseData: poses
        )
        return try PoseBasedAnalysisService().analyzeRunning(recording: recording, poseData: poses, videoAspect: aspect)
    }

    private struct SeededRandom: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func makeRunningPoses(frameCount: Int) -> [PoseDetectionResult] {
        (0..<frameCount).map { frame in
            let t = Double(frame)
            // The feet pass each other every 20 frames, 90 times a minute.
            let phase = (2.0 * Double.pi * t) / 40.0
            let swing = 0.1 * sin(phase)
            let leftAnkleX = 0.5 + swing
            let rightAnkleX = 0.5 - swing

            let timestamp = Date(timeIntervalSince1970: t / 30.0)
            let keypoints: [PoseKeypoint] = [
                kp(.nose, x: 0.50, y: 0.86, timestamp: timestamp),
                kp(.leftShoulder, x: 0.46, y: 0.74, timestamp: timestamp),
                kp(.rightShoulder, x: 0.54, y: 0.74, timestamp: timestamp),
                kp(.leftHip, x: 0.47, y: 0.54, timestamp: timestamp),
                kp(.rightHip, x: 0.53, y: 0.54, timestamp: timestamp),
                kp(.leftKnee, x: 0.47, y: 0.38, timestamp: timestamp),
                kp(.rightKnee, x: 0.53, y: 0.38, timestamp: timestamp),
                kp(.leftAnkle, x: leftAnkleX, y: 0.23, timestamp: timestamp),
                kp(.rightAnkle, x: rightAnkleX, y: 0.23, timestamp: timestamp),
                kp(.root, x: 0.50, y: 0.52, timestamp: timestamp),
            ]

            return PoseDetectionResult(keypoints: keypoints, frameIndex: frame, timestamp: timestamp)
        }
    }

    private func kp(_ joint: BodyJoint, x: Double, y: Double, timestamp: Date) -> PoseKeypoint {
        PoseKeypoint(
            name: joint.rawValue,
            position: CGPoint(x: x, y: y),
            confidence: 1.0,
            timestamp: timestamp
        )
    }
}
