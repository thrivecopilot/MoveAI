import XCTest
@testable import MoveAI

final class SeekQueueTests: XCTestCase {
    private func drag(_ time: Double) -> SeekQueue.Request { .init(time: time, isExact: false) }
    private func exact(_ time: Double) -> SeekQueue.Request { .init(time: time, isExact: true) }

    func testFirstRequestStartsAtOnce() {
        var queue = SeekQueue()
        XCTAssertEqual(queue.request(drag(1)), drag(1))
        XCTAssertTrue(queue.isSeeking)
    }

    func testOnlyOneSeekIsInFlightAndNewestTargetWins() {
        var queue = SeekQueue()
        _ = queue.request(drag(1))
        XCTAssertNil(queue.request(drag(2)))
        XCTAssertNil(queue.request(drag(3)))
        XCTAssertNil(queue.request(drag(4)))

        XCTAssertEqual(queue.finish(), drag(4), "Targets 2 and 3 are out of date")
        XCTAssertNil(queue.finish())
        XCTAssertFalse(queue.isSeeking)
    }

    func testFastDragKeepsShowingFrames() {
        var queue = SeekQueue()
        var shown: [Double] = []
        _ = queue.request(drag(0))
        // Ten touches arrive for each seek that ends.
        for touch in 1...100 {
            _ = queue.request(drag(Double(touch)))
            if touch % 10 == 0, let inFlight = queue.inFlight {
                shown.append(inFlight.time)
                _ = queue.finish()
            }
        }
        XCTAssertEqual(shown, [0, 10, 20, 30, 40, 50, 60, 70, 80, 90])
    }

    func testDragEndsWithExactSeek() {
        var queue = SeekQueue()
        _ = queue.request(drag(1))
        _ = queue.request(drag(2))
        _ = queue.request(exact(2))
        XCTAssertEqual(queue.finish(), exact(2))
    }

    func testExactSeekRunsAfterDragSeekToTheSameTime() {
        var queue = SeekQueue()
        _ = queue.request(drag(2))
        _ = queue.request(exact(2))
        XCTAssertEqual(queue.finish(), exact(2), "The drag seek may have stopped on a nearby frame")
    }

    func testReturningToTheTargetInFlightDropsTheOtherTarget() {
        var queue = SeekQueue()
        _ = queue.request(exact(1))
        _ = queue.request(exact(5))
        _ = queue.request(exact(1))
        XCTAssertNil(queue.finish())
    }

    func testNewSeekStartsAtOnceAfterTheQueueEmpties() {
        var queue = SeekQueue()
        _ = queue.request(exact(1))
        _ = queue.finish()
        XCTAssertEqual(queue.request(drag(3)), drag(3))
    }
}
