import XCTest
@testable import MoveAI

final class PoseProjectionTests: XCTestCase {
    private let size = CGSize(width: 90, height: 160)
    /// The camera delivers its picture lying on its side, and Vision counts up from the bottom.
    private let stored = CGPoint(x: 0.25, y: 0.9)

    func testBackCameraPreviewMatchesTheRecording() {
        let live = PoseProjection(size: size, isRecordedLive: true, isMirrored: false).point(stored)
        let recording = PoseProjection(size: size, isRecordedLive: true).point(stored)
        XCTAssertEqual(live, recording)
        XCTAssertEqual(live.x, 81, accuracy: 0.001)
        XCTAssertEqual(live.y, 40, accuracy: 0.001)
    }

    func testFrontCameraPreviewIsTheMirrorImageOfTheRecording() {
        let live = PoseProjection(size: size, isRecordedLive: true, isMirrored: true).point(stored)
        XCTAssertEqual(live.x, 9, accuracy: 0.001)
        XCTAssertEqual(live.y, 40, accuracy: 0.001)
    }

    func testImportedVideoIsUpright() {
        let point = PoseProjection(size: size, isRecordedLive: false).point(CGPoint(x: 0.25, y: 0.9))
        XCTAssertEqual(point.x, 22.5, accuracy: 0.001)
        XCTAssertEqual(point.y, 16, accuracy: 0.001)
    }
}
