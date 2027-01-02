import Foundation
import Observation

/// One attempt owns its transferred copy until the session accepts it. A cancelled or
/// replaced attempt may return from Photos or thumbnail generation long after its UI left.
@MainActor @Observable
final class VideoImportFlow<Step> {
    private(set) var attempt: UUID?
    private(set) var progress: Double?
    private(set) var step: Step?
    var isPreparing: Bool { attempt != nil && progress == nil }

    func begin() -> UUID {
        reset()
        let id = UUID()
        attempt = id
        return id
    }

    func reset() {
        attempt = nil
        progress = nil
        step = nil
    }

    func report(_ value: Double, step: Step, for id: UUID) {
        guard attempt == id, !Task.isCancelled else { return }
        self.step = step
        progress = value
    }

    private func check(_ id: UUID) throws {
        try Task.checkCancellation()
        guard attempt == id else { throw CancellationError() }
    }

    // receiveCopy must return a unique app-owned temporary copy, never the Photos source.
    func run<Frame, Recording>(
        _ id: UUID,
        receiveCopy: @MainActor () async throws -> URL,
        moveCopy: @MainActor (URL) throws -> URL,
        thumbnail: @MainActor (URL) async -> Frame,
        analyze: @MainActor (URL, Frame) async throws -> Recording,
        commit: @MainActor (Recording) -> Void,
        failed: @MainActor (Error) -> Void
    ) async {
        var ownedCopy: URL?
        defer {
            if let ownedCopy { try? FileManager.default.removeItem(at: ownedCopy) }
        }
        do {
            try check(id)
            let temp = try await receiveCopy()
            ownedCopy = temp
            try check(id)
            let video = try moveCopy(temp)
            ownedCopy = video
            let frame = await thumbnail(video)
            try check(id)
            let recording = try await analyze(video, frame)
            try check(id)
            // No suspension between the final check and transferring ownership.
            ownedCopy = nil
            reset()
            commit(recording)
        } catch {
            guard attempt == id, !Task.isCancelled else { return }
            reset()
            failed(error)
        }
    }
}
