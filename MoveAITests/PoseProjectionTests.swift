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

    func testOlderAndNewRecordingsAreExportedInTheSamePlace() {
        let old = ShareVideoExporter.mappedPosePoint(for: sideways, renderSize: size, isRecordedLive: true)
        let new = ShareVideoExporter.mappedPosePoint(for: upright, renderSize: size, isRecordedLive: false)
        // The exporter counts up from the bottom: 40 from the top of 160 is 120.
        for point in [old, new] {
            XCTAssertEqual(point.x, 81, accuracy: 0.001)
            XCTAssertEqual(point.y, 120, accuracy: 0.001)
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
}
