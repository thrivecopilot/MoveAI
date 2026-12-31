import XCTest
@testable import MoveAI

final class CameraCaptureOutputsTests: XCTestCase {
    func testFailedMovieDoesNotInstallFramesOrEnableRecording() {
        var outputs = CameraCaptureOutputs<String, String>()
        XCTAssertEqual(outputs.attachMissing(movie: { nil }, frames: { XCTFail("unexpected frames"); return nil }), .movie)
        XCTAssertFalse(outputs.isReady)
        XCTAssertNil(outputs.attachMissing(movie: { "movie" }, frames: { "frames" }))
        XCTAssertTrue(outputs.isReady)
    }

    func testFailedFramesRetryKeepsMovieAndDoesNotDuplicateEitherOutput() {
        var outputs = CameraCaptureOutputs<String, String>()
        XCTAssertEqual(outputs.attachMissing(movie: { "original" }, frames: { nil }), .frames)
        XCTAssertFalse(outputs.isReady)
        XCTAssertEqual(outputs.movie, "original")
        XCTAssertNil(outputs.attachMissing(movie: { XCTFail("duplicate movie"); return nil }, frames: { "frames" }))
        XCTAssertTrue(outputs.isReady)
        XCTAssertNil(outputs.attachMissing(movie: { XCTFail("duplicate movie"); return nil },
                                          frames: { XCTFail("duplicate frames"); return nil }))
        XCTAssertEqual(outputs.movie, "original")
        XCTAssertEqual(outputs.frames, "frames")
    }
}
