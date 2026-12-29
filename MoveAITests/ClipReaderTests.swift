import XCTest
@testable import MoveAI

@MainActor
final class ClipReaderTests: XCTestCase {
    private struct ReadFailure: Error {}
    private let manager = SessionManager()
    private var added: [Session] = []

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
        XCTAssertTrue(ClipReader.needsReading(session, poses: []))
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
        XCTAssertFalse(ClipReader.needsReading(result, poses: poses))
        XCTAssertEqual(result.poseData?.count, 3)
        XCTAssertNil(reader.percent[session.id])
    }

    func testNotesWrittenWhileReadingAreKept() async throws {
        let session = recordedClip()
        let reader = ClipReader { [manager, poses] session, progress in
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
        XCTAssertTrue(ClipReader.needsReading(try saved(session), poses: []))

        fails = false
        try await reader.readAndSave(session, in: manager)
        XCTAssertFalse(ClipReader.needsReading(try saved(session), poses: []))
    }

    func testImportsAndOlderRecordingsAreLeftAlone() {
        let url = URL(fileURLWithPath: "/tmp/clip.mov")
        XCTAssertFalse(ClipReader.needsReading(Session(movementType: .squat, videoURL: url), poses: []))
        let older = Session(movementType: .squat, videoURL: url, isRecordedLive: true)
        XCTAssertFalse(ClipReader.needsReading(older, poses: poses))
        let scored = Session(
            movementType: .squat,
            videoURL: url,
            analysisResult: AnalysisResult(score: 80, feedback: []),
            isRecordedLive: true
        )
        XCTAssertFalse(ClipReader.needsReading(scored, poses: []))
    }
}
