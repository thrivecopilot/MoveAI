import XCTest
import CoreGraphics
@testable import MoveAI

final class KinematicAnalyzerTests: XCTestCase {
    // Ten samples with constant hip/shoulder descent and a horizontal torso.
    // Use a nonzero rep start so this also guards against returning rep-local indices.
    private func observed(missingShoulder: Set<Int> = []) throws -> (KinematicAnalyzer.ObservedKinematics, SquatRep) {
        let poses = (0..<12).map { i -> PoseDetectionResult in
            let timestamp = Date(timeIntervalSince1970: Double(i) / 10)
            let hipY = 0.8 - Double(i - 2) * 0.03
            var joints = [PoseKeypoint(name: "leftHip", position: CGPoint(x: 0.5, y: hipY), confidence: 1)]
            if !missingShoulder.contains(i) {
                joints.append(PoseKeypoint(name: "leftShoulder", position: CGPoint(x: 0.3, y: hipY), confidence: 1))
            }
            return PoseDetectionResult(keypoints: joints, frameIndex: i, timestamp: timestamp)
        }
        let rep = SquatRep(repNumber: 1, startFrame: 2, endFrame: 11, startTime: 0.2, endTime: 1.1,
                           isFullRep: true, bottomFrame: 11, bottomTime: 1.1,
                           reachedDepth: true, returnedToStart: true)
        let kinematics = try XCTUnwrap(KinematicAnalyzer.calculateObservedKinematics(
            poses: poses, rep: rep, smoothedHeights: poses.map { Double($0.keypoints[0].position.y) },
            repStartHeight: 0.8, repBottomHeight: 0.53
        ))
        return (kinematics, rep)
    }

    func testDroppedTorsoSampleKeepsIndicesAndTimestampsAligned() throws {
        let (observed, _) = try observed(missingShoulder: [3])
        XCTAssertEqual(observed.frameIndices, [2, 4, 5, 6, 7, 8, 9, 10, 11])
        XCTAssertEqual(observed.torsoAngles.count, observed.frameIndices.count)
        XCTAssertEqual(observed.hipVelocities.count, observed.frameIndices.count)
        XCTAssertEqual(observed.shoulderVelocities.count, observed.frameIndices.count)
        // At the first observation the smoothing window is frames [2,4,5];
        // the next window is [2,4,5,6]. The means differ by -0.0175,
        // across 0.2 seconds (not 0.1).
        XCTAssertEqual(observed.hipVelocities[0].y, -0.0875, accuracy: 1e-6)
        XCTAssertEqual(observed.shoulderVelocities[0].y, -0.0875, accuracy: 1e-6)
        XCTAssertEqual(observed.hipVelocities[5].y, -0.3, accuracy: 1e-6)
    }

    func testFullyVisibleRepRetainsMeasurements() throws {
        let (observed, _) = try observed()
        XCTAssertEqual(observed.frameIndices, Array(2...11))
        XCTAssertEqual(observed.torsoAngles, Array(repeating: 90, count: 10))
        XCTAssertEqual(observed.hipVelocities[0].y, -0.15, accuracy: 1e-6)
        XCTAssertEqual(observed.hipVelocities[5].y, -0.3, accuracy: 1e-6)
        XCTAssertEqual(observed.shoulderVelocities[5].y, -0.3, accuracy: 1e-6)
    }

    func testBottomLeanWarningUsesSourceFrameRange() throws {
        let (observed, rep) = try observed(missingShoulder: [3])
        // Deliberately upright reference so the horizontal synthetic torso
        // reliably triggers a bias finding at the bottom.
        let deviations = FormDeviationAnalyzer.analyzeDeviations(
            observed: observed,
            ideal: .init(torsoAngles: [0, 0], shinAngles: [0, 0], depths: [0, 1]),
            segmentLengths: .init(shinLength: 1, femurLength: 1, torsoLength: 1),
            rep: rep, confidence: 1
        )
        let warning = try XCTUnwrap(deviations.first { $0.type == .torsoBias })
        XCTAssertEqual(warning.frameRange, 10..<11)
    }
}
