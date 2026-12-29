import XCTest
@testable import MoveAI

/// Clips filmed in the app: long sets, very short ones, and those saved by older versions.
@MainActor
final class RecordingScoringTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Frame: Decodable {
            let i: Int?
            let t: Double
            let k: [String: [Double]]
        }
        let aspect: Double?
        let width: Double?
        let height: Double?
        let frames: [Frame]
    }

    /// Vision reports these joints only (no heels or toes).
    private static let visionJoints: Set<String> = [
        "nose", "leftEye", "rightEye", "leftEar", "rightEar", "neck",
        "leftShoulder", "rightShoulder", "leftElbow", "rightElbow", "leftWrist", "rightWrist",
        "leftHip", "rightHip", "root", "leftKnee", "rightKnee", "leftAnkle", "rightAnkle"
    ]

    /// - Parameter timeScale: Seconds in one unit of the fixture's time.
    private func load(_ path: String, timeScale: Double = 1) throws -> (poses: [PoseDetectionResult], aspect: Double) {
        let url = MuayThaiLabeledFixtureRunner.testVideosDirectory().appendingPathComponent("\(path).json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let poses = fixture.frames.enumerated().map { index, frame in
            PoseDetectionResult(
                keypoints: frame.k.compactMap { name, value in
                    guard Self.visionJoints.contains(name), value[2] > 0.1 else { return nil }
                    return PoseKeypoint(name: name, position: CGPoint(x: value[0], y: value[1]), confidence: Float(value[2]))
                },
                frameIndex: frame.i ?? index,
                timestamp: Date(timeIntervalSince1970: frame.t * timeScale)
            )
        }
        let aspect = try XCTUnwrap(fixture.aspect ?? fixture.width.flatMap { width in fixture.height.map { width / $0 } })
        return (poses, aspect)
    }

    private func reps(_ poses: [PoseDetectionResult], aspect: Double) throws -> Int {
        try SquatAnalyzer.analyzeFullSequence(poses, videoAspect: aspect).get().reps.count
    }

    func testEveryRepOfALongSetIsCounted() throws {
        let set = try load("pose_stress_fixtures/squat_10reps_44s")
        XCTAssertGreaterThan(set.poses.count, 1000)
        XCTAssertEqual(try reps(set.poses, aspect: set.aspect), 10)
    }

    func testAVeryShortRecordingGivesAnErrorInsteadOfCrashing() throws {
        let clip = try load("pose_stress_fixtures/seven_usable_poses")
        XCTAssertThrowsError(try reps(clip.poses, aspect: clip.aspect))
        for count in 0...12 {
            let start = Array(try load("pose_stress_fixtures/squat_10reps_44s").poses.prefix(count))
            _ = SquatAnalyzer.analyzeFullSequence(start, videoAspect: clip.aspect)
        }
    }
}
