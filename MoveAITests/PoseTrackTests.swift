import XCTest
@testable import MoveAI

final class PoseTrackTests: XCTestCase {
    private func pose(_ index: Int, x: Double?, timestamp: Double = 0, confidence: Float = 0.9) -> PoseDetectionResult {
        let keypoints = x.map {
            [PoseKeypoint(name: "leftWrist", position: CGPoint(x: $0, y: 0.5), confidence: confidence)]
        } ?? []
        return PoseDetectionResult(
            keypoints: keypoints,
            frameIndex: index,
            timestamp: Date(timeIntervalSince1970: timestamp)
        )
    }

    private func importedTrack(_ xs: [Double?]) -> PoseTrack {
        PoseTrack(
            poses: xs.enumerated().map { pose($0.offset, x: $0.element) },
            isRecordedLive: false,
            duration: Double(xs.count) / 30
        )
    }

    private func x(_ track: PoseTrack, at time: Double) -> Double? {
        track.pose(at: time)?.keypoints.first.map { Double($0.position.x) }
    }

    // MARK: - Interpolation

    func testInterpolatesBetweenSamples() throws {
        let track = importedTrack((0..<30).map { Double($0) * 0.01 })
        XCTAssertEqual(try XCTUnwrap(x(track, at: 10.0 / 30)), 0.100, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(x(track, at: 10.25 / 30)), 0.1025, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(x(track, at: 10.5 / 30)), 0.105, accuracy: 1e-6)
    }

    func testInterpolatedJointUsesLowerConfidence() throws {
        let track = PoseTrack(
            poses: [pose(0, x: 0.1, confidence: 0.9), pose(1, x: 0.1, confidence: 0.4)],
            isRecordedLive: false,
            duration: 1
        )
        let keypoint = try XCTUnwrap(track.pose(at: 0.5 / 30)?.keypoints.first)
        XCTAssertEqual(keypoint.confidence, 0.4)
    }

    func testMissingJointIsNotInvented() {
        var xs: [Double?] = Array(repeating: 0.5, count: 20)
        for index in 8...12 { xs[index] = nil }
        let track = importedTrack(xs)
        XCTAssertNil(x(track, at: 10.0 / 30))
        XCTAssertNotNil(track.pose(at: 10.0 / 30), "The sample exists, but the joint does not")
        XCTAssertNotNil(x(track, at: 7.4 / 30), "Still nearer the last sample with the joint")
        XCTAssertNil(x(track, at: 7.6 / 30))
    }

    func testObservedFrameKeepsItsOwnConfidence() throws {
        let track = PoseTrack(
            poses: [pose(0, x: 0.1, confidence: 0.95), pose(1, x: 0.2, confidence: 0.15),
                    pose(2, x: 0.3, confidence: 0.85)],
            isRecordedLive: false, duration: 1
        )
        for (time, expected) in [(0.0, Float(0.95)), (1.0 / 30, 0.15), (2.0 / 30, 0.85)] {
            let point = try XCTUnwrap(track.pose(at: time)?.keypoints.first)
            XCTAssertEqual(point.confidence, expected)
        }
        // A real interpolation still uses the lower confidence.
        XCTAssertEqual(track.pose(at: 0.5 / 30)?.keypoints.first?.confidence, 0.15)
    }

    func testObservedEndsOfLongGapAndTheirOuterHoldsAreDrawn() throws {
        let track = PoseTrack(
            poses: [pose(0, x: 0.1), pose(30, x: 0.9)], isRecordedLive: false, duration: 1
        )
        for (time, index, position) in [(-0.1, 0, 0.1), (0.0, 0, 0.1), (1.0, 30, 0.9), (1.1, 30, 0.9)] {
            let observed = try XCTUnwrap(track.pose(at: time))
            XCTAssertEqual(observed.frameIndex, index)
            XCTAssertEqual(try XCTUnwrap(observed.keypoints.first).position.x, position, accuracy: 1e-6)
        }
        for time in [-0.31, 0.01, 0.5, 0.99, 1.31] { XCTAssertNil(track.pose(at: time)) }
    }

    func testLongGapIsNotBridged() {
        let track = PoseTrack(
            poses: [pose(0, x: 0.1), pose(1, x: 0.1), pose(31, x: 0.9), pose(32, x: 0.9)],
            isRecordedLive: false,
            duration: 2
        )
        XCTAssertNil(track.pose(at: 0.5))
        XCTAssertNotNil(track.pose(at: 1.05))
    }

    func testHoldsBrieflyPastTheEnds() {
        let track = importedTrack(Array(repeating: 0.5, count: 30))
        XCTAssertNotNil(track.pose(at: 1.1))
        XCTAssertNil(track.pose(at: 1.5))
        XCTAssertNil(track.pose(at: -0.5))
    }

    func testEmptyAndSinglePose() {
        XCTAssertNil(importedTrack([]).pose(at: 0))
        XCTAssertEqual(x(importedTrack([0.3]), at: 0.1), 0.3)
    }

    // MARK: - Smoothing

    func testSingleFrameJumpIsRemoved() throws {
        var xs = Array(repeating: 0.5, count: 20)
        xs[10] = 0.9
        XCTAssertEqual(try XCTUnwrap(x(importedTrack(xs), at: 10.0 / 30)), 0.5, accuracy: 1e-6)
    }

    func testShakeIsReduced() throws {
        let shake: [Double] = [0.01, -0.004, -0.01, 0.006]
        let xs: [Double] = (0..<40).map { 0.5 + shake[$0 % 4] }
        let track = importedTrack(xs)
        let drawn = try (10..<30).map { try XCTUnwrap(x(track, at: Double($0) / 30)) }
        func jitter(_ values: [Double]) -> Double {
            var total = 0.0
            for index in 1..<(values.count - 1) {
                let middle = (values[index - 1] + values[index + 1]) / 2
                total += abs(values[index] - middle)
            }
            return total
        }
        XCTAssertLessThan(jitter(drawn), jitter(Array(xs[10..<30])) * 0.5)
    }

    func testSmoothingDoesNotDelaySteadyMovement() throws {
        let track = importedTrack((0..<60).map { Double($0) * 0.01 })
        for frame in 5..<55 {
            XCTAssertEqual(try XCTUnwrap(x(track, at: Double(frame) / 30)), Double(frame) * 0.01, accuracy: 1e-6)
        }
    }

    // MARK: - Imported video timing

    func testImportedPosesIgnoreWholeSecondTimestamps() throws {
        // Older builds saved timestamps without the fraction of a second.
        let poses = (0..<90).map { pose($0, x: Double($0) * 0.01, timestamp: Double($0 / 30)) }
        let track = PoseTrack(poses: poses, isRecordedLive: false, duration: 3)
        XCTAssertEqual(try XCTUnwrap(x(track, at: 1.5)), 0.45, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(x(track, at: 1.9)), 0.57, accuracy: 1e-6)
    }

    func testImportedPoseIsDrawnOnTheFrameItCameFrom() throws {
        // The second frame starts early, as in right_round_kick.mov. x is the frame's own start time.
        let starts = [0, 0.008] + (1..<60).map { 0.008 + Double($0) / 30 }
        let frameTimes = VideoFrameTimes(starts: starts, averageFrameRate: 30)
        let poses = (0..<59).map { index -> PoseDetectionResult in
            pose(index, x: frameTimes.sampledFrameStart(for: Double(index) / 30))
        }
        let track = PoseTrack(poses: poses, isRecordedLive: false, duration: 2, frameTimes: frameTimes)
        for start in starts[5..<50] {
            let shown = frameTimes.frameStart(at: start + 0.02)
            XCTAssertEqual(try XCTUnwrap(x(track, at: shown)), start, accuracy: 0.001)
        }
    }

    // MARK: - Camera recording timing

    func testRecordedPosesFollowUnevenTimestamps() throws {
        // x is the true video time. Samples come at 10 a second, then 20 a second.
        let start = 1_700_000_000.25
        let slow: [Double] = (0..<20).map { Double($0) * 0.1 }
        let fast: [Double] = (0...40).map { 2 + Double($0) * 0.05 }
        let times = slow + fast
        let poses = times.enumerated().map { pose($0.offset + 1, x: $0.element, timestamp: start + $0.element) }
        let track = PoseTrack(poses: poses, isRecordedLive: true, duration: 4)
        for time in [0.5, 1.25, 2.5, 3.33] {
            XCTAssertEqual(try XCTUnwrap(x(track, at: time)), time, accuracy: 0.01)
        }
    }

    func testRecordingWithTrimmedStartIsTimedFromTheEnd() throws {
        // A 50 s recording that kept only its last 1000 poses.
        let start = 1_700_000_000.5
        let poses = (500..<1500).map { index -> PoseDetectionResult in
            let time = Double(index) / 30
            return pose(index, x: time, timestamp: start + time)
        }
        let track = PoseTrack(poses: poses, isRecordedLive: true, duration: 1499.0 / 30)
        XCTAssertEqual(try XCTUnwrap(x(track, at: 40)), 40, accuracy: 0.01)
        XCTAssertNil(track.pose(at: 5), "No poses were kept for the start")
    }

    func testRecordedWholeSecondTimestampsAreSpreadOut() throws {
        // Starts and ends part-way through a second, like a real recording.
        let start = 1_700_000_000.6
        let count = 100
        let poses = (0..<count).map { index -> PoseDetectionResult in
            let time = Double(index) / 20
            return pose(index + 1, x: time, timestamp: (start + time).rounded(.down))
        }
        let track = PoseTrack(poses: poses, isRecordedLive: true, duration: Double(count - 1) / 20)
        for time in stride(from: 0.5, through: 4.5, by: 0.1) {
            XCTAssertEqual(try XCTUnwrap(x(track, at: time)), time, accuracy: 0.1)
        }
    }
}
