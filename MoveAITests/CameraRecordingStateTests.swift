import Foundation
import XCTest
@testable import MoveAI

final class CameraRecordingStateTests: XCTestCase {
    private let first = URL(fileURLWithPath: "/synthetic/first.mov")
    private let second = URL(fileURLWithPath: "/synthetic/second.mov")

    func testUnexpectedUsableFinishStopsRecordingAndCanBeConsumedOnce() throws {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertTrue(state.isRecording)
        XCTAssertEqual(state.didFinish(first, isUsable: true), .present)
        XCTAssertFalse(state.isRecording)
        XCTAssertTrue(state.isFinishing)
        XCTAssertFalse(state.canStart)
        XCTAssertFalse(state.requestStop())
        let result = try XCTUnwrap(state.completion)
        XCTAssertEqual(result.url, first)
        XCTAssertTrue(result.isUsable)
        XCTAssertEqual(state.takeCompletion(result), result)
        XCTAssertNil(state.takeCompletion(result))
        XCTAssertEqual(state.didFinish(first, isUsable: true), .ignore)
        XCTAssertTrue(state.canStart)
    }

    func testUnexpectedFailureStopsRecordingAndPresentsNoUsableMovie() throws {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertEqual(state.didFinish(first, isUsable: false), .present)
        XCTAssertFalse(state.isRecording)
        let result = try XCTUnwrap(state.completion)
        XCTAssertFalse(result.isUsable)
        XCTAssertEqual(state.takeCompletion(result), result)
        XCTAssertTrue(state.canStart)
    }

    func testNormalStopWaitsForMatchingDelegateAndIgnoresDuplicates() throws {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertTrue(state.requestStop())
        XCTAssertFalse(state.requestStop())
        XCTAssertFalse(state.isRecording)
        XCTAssertTrue(state.isFinishing)
        XCTAssertNil(state.completion)
        XCTAssertEqual(state.didFinish(second, isUsable: true), .ignore)
        XCTAssertEqual(state.didFinish(first, isUsable: true), .present)
        XCTAssertEqual(state.didFinish(first, isUsable: false), .ignore)
        let result = try XCTUnwrap(state.completion)
        XCTAssertTrue(result.isUsable)
        XCTAssertEqual(state.takeCompletion(result), result)
    }

    func testFinishMatchesTheSameMovieWhenTheFolderIsWrittenAnotherWay() {
        let started = URL(fileURLWithPath: "/var/mobile/Documents/movie.mov")
        let finished = URL(fileURLWithPath: "/private/var/mobile/Documents/movie.mov")
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(started))
        XCTAssertTrue(state.requestStop())
        XCTAssertEqual(state.didFinish(finished, isUsable: true), .present)
        XCTAssertEqual(state.completion?.url, finished)

        var discarded = CameraRecordingState.idle
        XCTAssertTrue(discarded.begin(started))
        XCTAssertEqual(discarded.cancel(), .stop)
        XCTAssertEqual(discarded.didFinish(finished, isUsable: true), .delete)
        XCTAssertTrue(discarded.canStart)
    }

    func testFailedUserStopPresentsOneFailure() throws {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertTrue(state.requestStop())
        XCTAssertEqual(state.didFinish(first, isUsable: false), .present)
        let result = try XCTUnwrap(state.completion)
        XCTAssertFalse(result.isUsable)
        XCTAssertEqual(state.takeCompletion(result), result)
        XCTAssertEqual(state.didFinish(first, isUsable: false), .ignore)
        XCTAssertTrue(state.canStart)
    }

    func testDiscardWhileRecordingStopsAndDeletesOnlyMatchingMovie() {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertEqual(state.cancel(), .stop)
        XCTAssertFalse(state.isRecording)
        XCTAssertFalse(state.begin(second))
        XCTAssertEqual(state.didFinish(second, isUsable: false), .ignore)
        XCTAssertEqual(state.didFinish(first, isUsable: false), .delete)
        XCTAssertNil(state.completion)
        XCTAssertTrue(state.begin(second))
        XCTAssertEqual(state.didFinish(first, isUsable: true), .ignore)
        XCTAssertTrue(state.isRecording)
    }

    func testDiscardWhileFinishingNeverPresentsResult() {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertTrue(state.requestStop())
        XCTAssertEqual(state.cancel(), .none)
        XCTAssertFalse(state.isFinishing)
        XCTAssertEqual(state.didFinish(first, isUsable: true), .delete)
        XCTAssertNil(state.completion)
        XCTAssertTrue(state.canStart)
    }

    func testDismissalAfterDelegateBeforeScreenConsumesResult() throws {
        var state = CameraRecordingState.idle
        XCTAssertTrue(state.begin(first))
        XCTAssertEqual(state.didFinish(first, isUsable: true), .present)
        let result = try XCTUnwrap(state.completion)
        XCTAssertEqual(state.cancel(), .delete(first))
        XCTAssertNil(state.takeCompletion(result))
        XCTAssertTrue(state.begin(second))
        XCTAssertEqual(state.didFinish(second, isUsable: true), .present)
        XCTAssertNil(state.takeCompletion(result))
        XCTAssertEqual(state.completion?.url, second)
    }
}
