import XCTest
@testable import MoveAI

@MainActor
final class ClipReaderTests: XCTestCase {
    private struct ReadFailure: Error {}
    private var manager: SessionManager!
    private var added: [Session] = []

    override func setUp() async throws {
        // Made here, not with the property: XCTest builds every test case before the first one
        // runs, and another class may delete the Sessions folder in between.
        manager = SessionManager()
    }

    override func tearDown() async throws {
        added.forEach { manager.deleteSession($0) }
        added = []
    }

    private let poses = (0..<3).map {
        PoseDetectionResult(
            keypoints: [PoseKeypoint(name: "nose", position: CGPoint(x: 0.5, y: 0.9), confidence: 0.9)],
            frameIndex: $0,
            timestamp: Date(timeIntervalSince1970: Double($0) / 30)
        )
    }

    private func recordedClip() -> Session {
        let session = Session(
            movementType: .squat,
            videoURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov"),
            isRecordedLive: true
        )
        manager.addSession(session)
        added.append(session)
        return session
    }

    private func saved(_ session: Session) throws -> Session {
        try XCTUnwrap(manager.sessions.first { $0.id == session.id })
    }

    func testARecordingIsReadOnceAndThenTreatedLikeAnImport() async throws {
        let session = recordedClip()
        var reads = 0
        let reader = ClipReader { [poses] _, _ in
            reads += 1
            try await Task.sleep(nanoseconds: 20_000_000)
            return poses
        }

        async let first: Void = reader.readAndSave(session, in: manager)
        async let second: Void = reader.readAndSave(session, in: manager)
        _ = try await (first, second)

        XCTAssertEqual(reads, 1)
        let result = try saved(session)
        XCTAssertFalse(result.isRecordedLive)
        XCTAssertEqual(result.poseData?.count, 3)
        XCTAssertNil(reader.percent[session.id])
    }

    func testNotesWrittenWhileReadingAreKept() async throws {
        let session = recordedClip()
        let reader = ClipReader { [manager = manager!, poses] session, progress in
            progress(0.52)
            manager.updateSession(Session(
                id: session.id,
                movementType: session.movementType,
                videoURL: session.videoURL,
                timestamp: session.timestamp,
                notes: "Felt heavy",
                isRecordedLive: true
            ))
            return poses
        }
        try await reader.readAndSave(session, in: manager)
        XCTAssertEqual(try saved(session).notes, "Felt heavy")
        XCTAssertFalse(try saved(session).isRecordedLive)
    }

    func testAFailedReadChangesNothingAndCanBeTriedAgain() async throws {
        let session = recordedClip()
        var fails = true
        let reader = ClipReader { [poses] _, _ in
            if fails { throw ReadFailure() }
            return poses
        }
        do {
            try await reader.readAndSave(session, in: manager)
            XCTFail("Expected the read to fail")
        } catch is ReadFailure {}
        let missing = await manager.storedPoses(for: try saved(session))
        XCTAssertNil(missing)

        fails = false
        try await reader.readAndSave(session, in: manager)
        let recovered = await manager.storedPoses(for: try saved(session))
        XCTAssertEqual(recovered?.count, 3)
    }

    private struct FakeAnalysis: AnalysisServiceProtocol {
        let analyze: (MovementRecording) throws -> AnalysisResult
        func analyzeMovement(_ recording: MovementRecording) async throws -> AnalysisResult {
            try analyze(recording)
        }
    }

    /// Remove/damage only the sidecar of the synthetic test session, then simulate a
    /// cold start so recovery can't accidentally pass by reading the in-memory cache.
    private func restoredClip(corrupt: Bool) throws -> (SessionManager, Session, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov")
        try Data("synthetic video placeholder".utf8).write(to: url)
        let session = Session(movementType: .muayThai, technique: .jab, fightStance: .orthodox,
                              videoURL: url, analysisResult: AnalysisResult(score: 80, feedback: []),
                              poseData: poses, notes: "Test note")
        manager.addSession(session)
        added.append(session)
        let sidecar = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Sessions/Poses/\(session.id.uuidString).json")
        if corrupt {
            try Data("broken".utf8).write(to: sidecar)
        } else {
            try FileManager.default.removeItem(at: sidecar)
        }
        let reopened = SessionManager()
        return (reopened, try XCTUnwrap(reopened.sessions.first { $0.id == session.id }), url)
    }

    func testMissingAndCorruptSidecarsRecoverFromVideoWithoutChangingPreviousScore() async throws {
        for corrupt in [false, true] {
            let (store, clip, url) = try restoredClip(corrupt: corrupt)
            defer { try? FileManager.default.removeItem(at: url) }
            let missing = await store.storedPoses(for: clip)
            XCTAssertNil(missing)
            var reads = 0
            let reader = ClipReader { [poses] session, _ in
                reads += 1
                XCTAssertEqual(session.videoURL, url)
                XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
                return poses
            }
            let recovered = try await reader.posesForReview(clip, in: store)
            XCTAssertEqual(recovered.count, 3)
            try await reader.scoreForReview(clip, poses: recovered, changingTo: nil, in: store,
                using: FakeAnalysis { _ in XCTFail("Opening a scored clip must not rescore it"); throw ReadFailure() })
            let cold = SessionManager()
            let again = try XCTUnwrap(cold.sessions.first { $0.id == clip.id })
            let reread = try await reader.posesForReview(again, in: cold)
            XCTAssertEqual(reread.count, 3)
            XCTAssertEqual(reads, 1)
            XCTAssertEqual(again.score, 80)
            XCTAssertEqual(again.technique, .jab)
            XCTAssertEqual(again.notes, "Test note")
        }
    }

    private func reviewRep(_ number: Int, from start: Double, to end: Double) -> SquatRep {
        SquatRep(repNumber: number, startFrame: number * 4 - 3, endFrame: number * 4 - 1,
                 startTime: start, endTime: end, isFullRep: true, bottomFrame: number * 4 - 2,
                 bottomTime: (start + end) / 2, reachedDepth: true, returnedToStart: true)
    }

    func testRecoveredPosesAdvanceThroughSavedClockRepsWithoutRescoring() async throws {
        let clock = 1_700_000_000.0
        let reps = [reviewRep(1, from: clock + 1, to: clock + 3),
                    reviewRep(2, from: clock + 5, to: clock + 7)]
        let fault = FormFeedback(category: .posture, message: "Test fault", severity: .warning,
                                 timestamp: 5, repNumber: 2)
        let original = AnalysisResult(score: 80, feedback: [fault], reps: reps)
        let session = Session(movementType: .squat,
                              videoURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov"),
                              analysisResult: original, notes: "Test note", isRecordedLive: true)
        manager.addSession(session)
        added.append(session)

        let reader = ClipReader { [poses] _, _ in
            (0...10).map { PoseDetectionResult(keypoints: poses[0].keypoints, frameIndex: $0,
                                               timestamp: Date(timeIntervalSince1970: Double($0))) }
        }
        let rebuilt = try await reader.posesForReview(session, in: manager)
        try await reader.scoreForReview(session, poses: rebuilt, changingTo: nil, in: manager,
            using: FakeAnalysis { _ in XCTFail("Opening a scored clip must not rescore it"); throw ReadFailure() })

        let stored = try saved(session)
        let result = try XCTUnwrap(stored.analysisResult)
        XCTAssertEqual(stored.notes, "Test note")
        XCTAssertEqual(result.score, 80)
        let storedReps = try XCTUnwrap(result.reps)
        XCTAssertEqual(storedReps.map(\.id), reps.map(\.id))
        XCTAssertEqual(storedReps.map(\.startTime), reps.map(\.startTime))
        let timeline = ReviewTimeline(result: result, firstPose: rebuilt.first?.timestamp, offset: 0)
        XCTAssertEqual(timeline.reps.map(\.start), [0, 4])
        XCTAssertEqual(timeline.reps.map(\.end), [2, 6])
        XCTAssertEqual(timeline.rep(at: 3)?.number, 1, "The prior rep stays selected in a gap")
        XCTAssertEqual(timeline.rep(at: 5)?.number, 2)
        let moment = try XCTUnwrap(result.feedback.first)
        XCTAssertEqual(timeline.time(of: moment), 5)
        XCTAssertEqual(timeline.span(around: moment).start, 4)
        XCTAssertEqual(timeline.span(around: moment).end, 6)
    }

    func testReviewClockFallbackIgnoresInvalidRangesAndKeepsRelativeTimes() {
        let clock = 1_700_000_000.0
        let result = AnalysisResult(score: 80, feedback: [],
            reps: [reviewRep(3, from: 8, to: 7), reviewRep(2, from: clock + 5, to: clock + 7),
                   reviewRep(1, from: clock + 1, to: clock + 3), reviewRep(4, from: clock + 8, to: .infinity)])
        for pose: Date? in [nil, Date(timeIntervalSince1970: 2), Date(timeIntervalSince1970: .nan)] {
            let timeline = ReviewTimeline(result: result, firstPose: pose, offset: 0.5)
            XCTAssertEqual(timeline.reps.map(\.number), [1, 2])
            XCTAssertEqual(timeline.reps.map(\.start), [0.5, 4.5])
        }
        let relative = AnalysisResult(score: 80, feedback: [],
            reps: [reviewRep(1, from: 1, to: 3), reviewRep(2, from: 5, to: 7)])
        let timeline = ReviewTimeline(result: relative, firstPose: Date(timeIntervalSince1970: 0), offset: 0.5)
        XCTAssertEqual(timeline.reps.map(\.start), [1.5, 5.5])
        XCTAssertEqual(timeline.reps.map(\.end), [3.5, 7.5])
    }

    func testFailedReassessmentRetainsPriorSelectionAndScoreUntilSuccess() async throws {
        let (store, clip, url) = try restoredClip(corrupt: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let failedReader = ClipReader { _, _ in throw ReadFailure() }
        do {
            _ = try await failedReader.posesForReview(clip, in: store)
            XCTFail("Read should fail")
        } catch is ReadFailure {}
        XCTAssertEqual(store.sessions.first { $0.id == clip.id }?.score, 80)

        let reader = ClipReader { [poses] _, _ in poses }
        let poses = try await reader.posesForReview(clip, in: store)
        let change = ClipReader.Selection(technique: .cross, stance: .southpaw)
        do {
            try await reader.scoreForReview(clip, poses: poses, changingTo: change, in: store,
                                           using: FakeAnalysis { _ in throw ReadFailure() })
            XCTFail("Reassessment should fail")
        } catch is ReadFailure {}
        var saved = try XCTUnwrap(SessionManager().sessions.first { $0.id == clip.id })
        XCTAssertEqual(saved.score, 80)
        XCTAssertEqual(saved.technique, .jab)
        XCTAssertEqual(saved.fightStance, .orthodox)
        try await reader.scoreForReview(clip, poses: poses, changingTo: change, in: store, using:
            FakeAnalysis { recording in
                XCTAssertEqual(recording.technique, .cross)
                XCTAssertEqual(recording.fightStance, .southpaw)
                return AnalysisResult(score: 95, feedback: [])
            })
        saved = try XCTUnwrap(SessionManager().sessions.first { $0.id == clip.id })
        XCTAssertEqual(saved.score, 95)
        XCTAssertEqual(saved.technique, .cross)
        XCTAssertEqual(saved.fightStance, .southpaw)
        XCTAssertEqual(saved.notes, "Test note")
    }

    func testCompletedEmptyReadIsNotRepeatedEvenAfterRelaunch() async throws {
        let session = recordedClip()
        var reads = 0
        let reader = ClipReader { _, _ in reads += 1; return [] }
        let first = try await reader.posesForReview(session, in: manager)
        XCTAssertTrue(first.isEmpty)
        let cold = SessionManager()
        let clip = try XCTUnwrap(cold.sessions.first { $0.id == session.id })
        let second = try await reader.posesForReview(clip, in: cold)
        XCTAssertTrue(second.isEmpty)
        XCTAssertEqual(reads, 1)
    }

    private let framesWithoutABody = (0..<3).map { PoseDetectionResult(keypoints: [], frameIndex: $0) }

    func testAClipWithNobodyInItIsSavedAsAnEmptyReadAndNotReadAgain() async throws {
        let session = recordedClip()
        var reads = 0
        let reader = ClipReader { [framesWithoutABody] _, _ in reads += 1; return framesWithoutABody }
        let first = try await reader.posesForReview(session, in: manager)
        XCTAssertTrue(first.isEmpty, "Review only says there is no body when the list is empty")
        let cold = SessionManager()
        let second = try await reader.posesForReview(try XCTUnwrap(cold.sessions.first { $0.id == session.id }), in: cold)
        XCTAssertTrue(second.isEmpty)
        XCTAssertEqual(reads, 1)
    }

    /// What earlier versions saved when body tracking failed on every frame.
    func testSavedFramesWithoutABodyAreReadOnceMoreAndKeepTheScore() async throws {
        let session = Session(movementType: .muayThai, technique: .jab, fightStance: .orthodox,
                              videoURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).mov"),
                              analysisResult: AnalysisResult(score: 83, feedback: []),
                              poseData: framesWithoutABody, notes: "Test note")
        manager.addSession(session)
        added.append(session)
        let cold = SessionManager()
        let clip = try XCTUnwrap(cold.sessions.first { $0.id == session.id })

        let failing = ClipReader { _, _ in throw ReadFailure() }
        do {
            _ = try await failing.posesForReview(clip, in: cold)
            XCTFail("Expected the read to fail")
        } catch is ReadFailure {}

        let reader = ClipReader { [poses] _, _ in poses }
        let recovered = try await reader.posesForReview(clip, in: cold)
        XCTAssertEqual(recovered.count, 3)
        let saved = try XCTUnwrap(SessionManager().sessions.first { $0.id == session.id })
        XCTAssertEqual(saved.score, 83)
        XCTAssertEqual(saved.technique, .jab)
        XCTAssertEqual(saved.notes, "Test note")
    }
}
