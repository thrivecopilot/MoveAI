import ImageIO
import XCTest
@testable import MoveAI

final class PoseProjectionTests: XCTestCase {
    private let size = CGSize(width: 90, height: 160)
    /// Upright, counted up from the bottom, as Vision returns it.
    private let upright = CGPoint(x: 0.9, y: 0.75)
    /// The same spot as stored by versions that gave Vision the camera's picture lying on its side.
    private let sideways = CGPoint(x: 0.25, y: 0.9)

    func testCameraPictureIsReadUpright() {
        XCTAssertEqual(PoseAnalysisService.cameraOrientation, .right)
    }

    func testBackCameraPreviewMatchesTheRecording() {
        let live = PoseProjection(size: size, isRecordedLive: false, isMirrored: false).point(upright)
        XCTAssertEqual(live.x, 81, accuracy: 0.001)
        XCTAssertEqual(live.y, 40, accuracy: 0.001)
    }

    func testFrontCameraPreviewIsTheMirrorImageOfTheRecording() {
        let live = PoseProjection(size: size, isRecordedLive: false, isMirrored: true).point(upright)
        XCTAssertEqual(live.x, 9, accuracy: 0.001)
        XCTAssertEqual(live.y, 40, accuracy: 0.001)
    }

    func testOlderRecordingsAreStillDrawnInTheSamePlace() {
        let old = PoseProjection(size: size, isRecordedLive: true).point(sideways)
        let new = PoseProjection(size: size, isRecordedLive: false).point(upright)
        XCTAssertEqual(old.x, new.x, accuracy: 0.001)
        XCTAssertEqual(old.y, new.y, accuracy: 0.001)
    }

    func testOlderAndNewRecordingsAreExportedInTheSamePlace() throws {
        func exported(_ position: CGPoint, isRecordedLive: Bool) throws -> CGPoint {
            let poses = (0..<30).map { index in
                PoseDetectionResult(
                    keypoints: [PoseKeypoint(name: "leftHip", position: position, confidence: 0.9)],
                    frameIndex: index,
                    timestamp: Date(timeIntervalSince1970: Double(index) / 30)
                )
            }
            let frames = ShareVideoExporter.poseFrames(
                for: poses, isRecordedLive: isRecordedLive, renderSize: size, duration: 1, frameRate: 30, frameTimes: VideoFrameTimes()
            )
            return try XCTUnwrap(frames.dropFirst(15).first?.limbs.flatMap(\.dots).first)
        }
        for point in [try exported(sideways, isRecordedLive: true), try exported(upright, isRecordedLive: false)] {
            XCTAssertEqual(point.x, 81, accuracy: 0.001)
            XCTAssertEqual(point.y, 40, accuracy: 0.001)
        }
    }

    func testOlderPosesAreTurnedUprightForScoring() {
        let pose = PoseDetectionResult(
            keypoints: [PoseKeypoint(name: "nose", position: sideways, confidence: 0.8)],
            frameIndex: 7,
            timestamp: Date(timeIntervalSince1970: 3)
        )
        let turned = pose.turnedUpright
        XCTAssertEqual(turned.keypoints[0].position.x, upright.x, accuracy: 0.001)
        XCTAssertEqual(turned.keypoints[0].position.y, upright.y, accuracy: 0.001)
        XCTAssertEqual(turned.frameIndex, 7)
        XCTAssertEqual(turned.timestamp, pose.timestamp)
    }

    func testSideFacingTheCameraDependsOnTheVideosRealShape() {
        // A front view in a landscape video. Taken for portrait, the shoulders look too close together.
        let joints: [(String, Double, Double)] = [
            ("leftShoulder", 0.55, 0.7), ("rightShoulder", 0.45, 0.7), ("leftHip", 0.54, 0.45), ("rightHip", 0.46, 0.45)
        ]
        let poses = (0..<10).map { index in
            PoseDetectionResult(
                keypoints: joints.map { PoseKeypoint(name: $0.0, position: CGPoint(x: $0.1, y: $0.2), confidence: 0.9) },
                frameIndex: index
            )
        }
        XCTAssertNil(BodySide.facingCamera(in: poses, isRecordedLive: false, aspectRatio: 16.0 / 9))
        XCTAssertNotNil(BodySide.facingCamera(in: poses, isRecordedLive: false, aspectRatio: 9.0 / 16))
    }
}
