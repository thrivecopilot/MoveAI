import XCTest
@testable import MoveAI

final class VideoFrameTimesTests: XCTestCase {
    private let uneven = VideoFrameTimes(starts: [0, 0.008, 0.042, 0.075, 0.108], averageFrameRate: 30)

    func testFrameStartUsesRealFrameTimes() {
        XCTAssertEqual(uneven.frameStart(at: 0.005), 0)
        XCTAssertEqual(uneven.frameStart(at: 0.033), 0.008)
        XCTAssertEqual(uneven.frameStart(at: 0.042), 0.042)
        XCTAssertEqual(uneven.frameStart(at: 0.0419), 0.042, "Just under a start belongs to that frame")
        XCTAssertEqual(uneven.frameStart(at: 9), 0.108)
        XCTAssertEqual(uneven.frameStart(at: -1), 0)
    }

    func testFrameStartFallsBackToAnEvenGrid() {
        let grid = VideoFrameTimes()
        XCTAssertEqual(grid.frameStart(at: 0.110), 0.1, accuracy: 1e-9)
        XCTAssertEqual(grid.frameStart(at: 0.134), 4.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(grid.frameStart(at: 0.1 - 1e-7), 0.1, accuracy: 1e-9)
        XCTAssertEqual(VideoFrameTimes(averageFrameRate: 0).frameStart(at: 0.2), 0.2, accuracy: 1e-9)
    }

    func testHoldTimeStaysOnTheLastFrame() {
        XCTAssertEqual(uneven.holdTime(for: 0.05, duration: 0.14), 0.05, "Inside the clip nothing changes")
        XCTAssertEqual(uneven.holdTime(for: 0.14, duration: 0.14), 0.108)
        XCTAssertEqual(uneven.holdTime(for: 5, duration: 0.14), 0.108)
        XCTAssertEqual(VideoFrameTimes().holdTime(for: 5.8, duration: 5), 5 - 1.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(VideoFrameTimes().holdTime(for: 1, duration: 0), 1, "Length not loaded yet")
        XCTAssertEqual(VideoFrameTimes(averageFrameRate: 0).holdTime(for: 9, duration: 0.5), 0)
    }

    func testSampledFrameMatchesTheExtractionRule() {
        // The rule in VideoFrameReader.forEachUniformSample, written the same way.
        func extracted(_ target: Double) -> Double {
            var previous: Double?
            var remaining = uneven.starts[...]
            while let current = remaining.first, current < target {
                previous = current
                remaining = remaining.dropFirst()
            }
            guard let previous, let current = remaining.first else { return remaining.first ?? previous! }
            return abs(current - target) <= abs(previous - target) ? current : previous
        }
        for step in 0...150 {
            let target = Double(step) / 1000
            XCTAssertEqual(uneven.sampledFrameStart(for: target), extracted(target), "target \(target)")
        }
        XCTAssertEqual(VideoFrameTimes().sampledFrameStart(for: 0.5), 0.5)
    }
}
