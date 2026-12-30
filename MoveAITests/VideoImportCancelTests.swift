import XCTest
@testable import MoveAI

@MainActor
final class VideoImportCancelTests: XCTestCase {
    func testCancellingStopsTheReadingInsteadOfFinishingIt() async throws {
        let url = try await TestVideo.write(size: CGSize(width: 180, height: 320), seconds: 4)
        defer { try? FileManager.default.removeItem(at: url) }
        let processor = VideoProcessor()
        var task: Task<MovementRecording, Error>?
        var highest = 0.0
        task = Task {
            try await processor.processVideo(url, movementType: .squat) { progress in
                highest = max(highest, progress)
                if progress > 0.25 { task?.cancel() }
            }
        }
        do {
            _ = try await XCTUnwrap(task).value
            XCTFail("Expected the import to stop")
        } catch is CancellationError {}
        XCTAssertLessThan(highest, 0.6)
        XCTAssertFalse(processor.isProcessing)
    }

    func testReadingRunsToTheEndWhenNotCancelled() async throws {
        let url = try await TestVideo.write(size: CGSize(width: 180, height: 320), seconds: 1)
        defer { try? FileManager.default.removeItem(at: url) }
        var last = 0.0
        #if targetEnvironment(simulator)
        // The simulator has no body tracking model. That must not pass for a clip with nobody in it.
        do {
            _ = try await VideoProcessor().processVideo(url, movementType: .squat) { last = $0 }
            XCTFail("Expected body tracking to fail")
        } catch VideoProcessingError.bodyTrackingFailed {}
        XCTAssertGreaterThan(last, 0.9)
        #else
        let recording = try await VideoProcessor().processVideo(url, movementType: .squat) { last = $0 }
        XCTAssertEqual(recording.poseData?.count, 30)
        XCTAssertEqual(last, 1)
        #endif
    }
}
