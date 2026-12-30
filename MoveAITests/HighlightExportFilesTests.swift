import Foundation
import XCTest
@testable import MoveAI

final class HighlightExportFilesTests: XCTestCase {
    private func withStore(_ body: (HighlightExportFiles, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(HighlightExportFiles(temporaryDirectory: root), root)
    }

    func testActivityOwnsFileUntilCompletionAndFinishingIsIdempotent() throws {
        try withStore { store, root in
            let original = root.appendingPathComponent("original.mov")
            try Data([1]).write(to: original)
            for _ in 0..<3 {
                var producer: HighlightExportFile? = try store.makeExport(for: .squat)
                let activity = try XCTUnwrap(producer)
                try Data([2]).write(to: activity.url)
                producer = nil
                XCTAssertEqual(try Data(contentsOf: activity.url), Data([2]))
                activity.finish()
                activity.finish()
                XCTAssertFalse(FileManager.default.fileExists(atPath: activity.url.path))
            }
            XCTAssertEqual(try Data(contentsOf: original), Data([1]))
        }
    }

    func testCancelledActivityRetainsFileForRetryUntilSuccessOrDismissal() throws {
        try withStore { store, _ in
            for completed in [true, false] {
                let file = try store.makeExport(for: .squat)
                try Data([1]).write(to: file.url)
                file.activityDidFinish(hasSelectedActivity: true, completed: false)
                XCTAssertEqual(try Data(contentsOf: file.url), Data([1]))
                if completed {
                    file.activityDidFinish(hasSelectedActivity: true, completed: true)
                } else {
                    file.activityDidFinish(hasSelectedActivity: false, completed: false)
                }
                XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
            }
        }
    }

    func testCancelledHandoffOrDismissedSheetReleasesFileWithoutCallback() throws {
        try withStore { store, _ in
            var file: HighlightExportFile? = try store.makeExport(for: .running)
            let url = try XCTUnwrap(file?.url)
            try Data([1]).write(to: url)
            file?.activityDidFinish(hasSelectedActivity: true, completed: false)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            file = nil
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testSweepRemovesOnlyOwnedFilesAndRecognizesPreviousVersionNames() throws {
        try withStore { store, root in
            let exp = try store.makeExport(for: .muayThai)
            let legacy = root.appendingPathComponent("MoveAI-bench-press-1234ABCD.mp4")
            let normal = root.appendingPathComponent("imported_1234ABCD.mov")
            let lookalike = root.appendingPathComponent("MoveAI-bench-press-1234ABCD-copy.mp4")
            let unrelated = exp.url.deletingLastPathComponent().appendingPathComponent("unrelated.mp4")
            let subdir = root.appendingPathComponent("MoveAI-running-0123ABCD.mp4", isDirectory: true)
            try FileManager.default.createDirectory(at: subdir, withIntermediateDirectories: true)
            let nested = subdir.appendingPathComponent("keep")
            for url in [exp.url, legacy, normal, lookalike, unrelated, nested] { try Data([1]).write(to: url) }
            let link = root.appendingPathComponent("MoveAI-running-FEEDBEEF.mp4")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: normal)
            store.removeLeftovers()
            for url in [exp.url, legacy] { XCTAssertFalse(FileManager.default.fileExists(atPath: url.path)) }
            for url in [normal, lookalike, unrelated, nested, link] { XCTAssertEqual(try Data(contentsOf: url), Data([1])) }
        }
    }
}
