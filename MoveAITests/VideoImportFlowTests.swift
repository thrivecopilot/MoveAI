import Foundation
import XCTest
@testable import MoveAI

@MainActor
final class VideoImportFlowTests: XCTestCase {
    private enum ReadError: Error { case failed }

    private final class Files {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var source: URL { dir.appendingPathComponent("source.mov") }
        var temp: URL { dir.appendingPathComponent("copy.mov") }
        var saved: URL { dir.appendingPathComponent("saved.mov") }
        init() throws {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data([1, 2, 3]).write(to: source)
        }
        func copy() throws -> URL {
            try FileManager.default.copyItem(at: source, to: temp)
            return temp
        }
        func move(_ input: URL) throws -> URL {
            try FileManager.default.moveItem(at: input, to: saved)
            return saved
        }
        func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }
        deinit { try? FileManager.default.removeItem(at: dir) }
    }

    private final class Gate {
        let entered = XCTestExpectation(description: "entered handoff stage")
        var waiter: CheckedContinuation<Void, Never>?
        func wait() async {
            await withCheckedContinuation { c in waiter = c; entered.fulfill() }
        }
        func release() { waiter?.resume(); waiter = nil }
    }

    func testCancelledDelayedTransferOnlyRemovesItsCopy() async throws {
        let flow = VideoImportFlow<String>(), files = try Files(), gate = Gate()
        let id = flow.begin()
        let task = Task { @MainActor in
            await flow.run(id, receiveCopy: {
                await gate.wait()
                return try files.copy() // Photos returns a copy even after cancellation
            }, moveCopy: { _ in XCTFail("late copy was moved"); throw ReadError.failed },
               thumbnail: { _ in XCTFail("late thumbnail") },
               analyze: { _, _ in XCTFail("late analysis") },
               commit: { _ in XCTFail("late session") }, failed: { _ in XCTFail("cancel alert") })
        }
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertTrue(flow.isPreparing)
        XCTAssertNil(flow.progress)
        flow.reset()
        task.cancel()
        let second = flow.begin()
        gate.release()
        await task.value
        XCTAssertEqual(flow.attempt, second)
        XCTAssertTrue(flow.isPreparing)
        XCTAssertTrue(files.exists(files.source))
        XCTAssertFalse(files.exists(files.temp))
        XCTAssertFalse(files.exists(files.saved))
    }

    func testReplacementWhileThumbnailSuspendedDoesNotStartOldAnalysis() async throws {
        let flow = VideoImportFlow<String>(), files = try Files(), gate = Gate()
        let id = flow.begin()
        let task = Task { @MainActor in
            await flow.run(id, receiveCopy: files.copy, moveCopy: files.move,
                thumbnail: { _ in await gate.wait(); return 1 },
                analyze: { _, _ in XCTFail("stale thumbnail started analysis") },
                commit: { _ in XCTFail("stale session") }, failed: { _ in XCTFail("stale alert") })
        }
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertTrue(flow.isPreparing)
        XCTAssertTrue(files.exists(files.saved))
        let newer = flow.begin() // exercise generation guard independently of Task.cancel
        flow.report(0.2, step: "reading", for: newer)
        gate.release()
        await task.value
        XCTAssertEqual(flow.attempt, newer)
        XCTAssertEqual(flow.progress, 0.2)
        XCTAssertTrue(files.exists(files.source))
        XCTAssertFalse(files.exists(files.saved))
    }

    func testStaleProcessorCannotUpdateProgressOrCommit() async throws {
        let flow = VideoImportFlow<String>(), files = try Files(), gate = Gate()
        let id = flow.begin()
        let task = Task { @MainActor in
            await flow.run(id, receiveCopy: files.copy, moveCopy: files.move,
                thumbnail: { _ in 0 }, analyze: { _, _ in
                    flow.report(0.1, step: "reading", for: id)
                    await gate.wait()
                    flow.report(1, step: "complete", for: id)
                    return 1
                }, commit: { _ in XCTFail("stale session") }, failed: { _ in XCTFail("stale error") })
        }
        await fulfillment(of: [gate.entered], timeout: 3)
        XCTAssertFalse(flow.isPreparing)
        XCTAssertEqual(flow.progress, 0.1)
        let newer = flow.begin()
        gate.release()
        await task.value
        XCTAssertEqual(flow.attempt, newer)
        XCTAssertNil(flow.progress)
        XCTAssertTrue(files.exists(files.source))
        XCTAssertFalse(files.exists(files.saved))
    }

    func testRealReadFailureCanRetrySameSourceAndCommitExactlyOnce() async throws {
        let flow = VideoImportFlow<String>(), files = try Files()
        var errors = 0, commits = [URL]()
        let first = flow.begin()
        await flow.run(first, receiveCopy: files.copy, moveCopy: files.move,
            thumbnail: { _ in 0 }, analyze: { _, _ -> URL in throw ReadError.failed },
            commit: { commits.append($0) }, failed: { _ in errors += 1 })
        XCTAssertNil(flow.attempt)
        XCTAssertEqual(errors, 1)
        XCTAssertTrue(commits.isEmpty)
        XCTAssertFalse(files.exists(files.saved))
        let retry = flow.begin()
        await flow.run(retry, receiveCopy: files.copy, moveCopy: files.move,
            thumbnail: { _ in 42 }, analyze: { url, frame in
                XCTAssertTrue(flow.isPreparing)
                XCTAssertEqual(frame, 42)
                flow.report(0.2, step: "reading", for: retry)
                XCTAssertFalse(flow.isPreparing)
                XCTAssertEqual(flow.step, "reading")
                return url
            }, commit: { commits.append($0) }, failed: { _ in errors += 1 })
        XCTAssertNil(flow.attempt)
        XCTAssertEqual(commits, [files.saved])
        XCTAssertEqual(errors, 1)
        XCTAssertEqual(try Data(contentsOf: files.saved), try Data(contentsOf: files.source))
        XCTAssertFalse(files.exists(files.temp))
    }

    func testTransferErrorFromSupersededAttemptDoesNotDismissNewOne() async throws {
        let flow = VideoImportFlow<String>(), files = try Files(), gate = Gate()
        let id = flow.begin()
        let task = Task { @MainActor in
            await flow.run(id, receiveCopy: { await gate.wait(); throw ReadError.failed },
                moveCopy: files.move, thumbnail: { _ in 0 }, analyze: { _, _ in 0 },
                commit: { _ in XCTFail("unexpected session") }, failed: { _ in XCTFail("stale alert") })
        }
        await fulfillment(of: [gate.entered], timeout: 3)
        let newer = flow.begin()
        gate.release()
        await task.value
        XCTAssertEqual(flow.attempt, newer)
        XCTAssertTrue(flow.isPreparing)
    }
}
