import Foundation

/// One movie's lifecycle, independent of the capture hardware. A terminal
/// callback belongs to its file URL, not whichever camera screen is visible.
enum CameraRecordingState: Equatable {
    struct Completion: Equatable {
        let url: URL
        let isUsable: Bool
    }

    enum FinishAction: Equatable {
        case present, delete, ignore
    }

    enum CancelAction: Equatable {
        case stop, delete(URL), none
    }

    case idle
    case recording(URL)
    case finishing(URL)
    case discarding(URL)
    case completed(Completion)

    var canStart: Bool { self == .idle }

    var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }

    var isFinishing: Bool {
        if case .finishing = self { return true }
        return completion != nil
    }

    var completion: Completion? {
        if case .completed(let result) = self { return result }
        return nil
    }

    mutating func begin(_ url: URL) -> Bool {
        guard canStart else { return false }
        self = .recording(url)
        return true
    }

    mutating func requestStop() -> Bool {
        guard case .recording(let url) = self else { return false }
        self = .finishing(url)
        return true
    }

    mutating func didFinish(_ url: URL, isUsable: Bool) -> FinishAction {
        switch self {
        case .recording(let active), .finishing(let active):
            guard Self.isSameMovie(active, url) else { return .ignore }
            self = .completed(Completion(url: url, isUsable: isUsable))
            return .present
        case .discarding(let active):
            guard Self.isSameMovie(active, url) else { return .ignore }
            self = .idle
            return .delete
        default:
            return .ignore
        }
    }

    /// Every movie has its own file name. The system may write the folder another way
    /// (`/var` or `/private/var`), and a missed match would leave the camera locked.
    private static func isSameMovie(_ a: URL, _ b: URL) -> Bool {
        a.lastPathComponent == b.lastPathComponent
    }

    mutating func takeCompletion(_ expected: Completion) -> Completion? {
        guard completion == expected else { return nil }
        self = .idle
        return expected
    }

    mutating func cancel() -> CancelAction {
        switch self {
        case .recording(let url):
            self = .discarding(url)
            return .stop
        case .finishing(let url):
            self = .discarding(url)
            // Stop was already requested; discard its eventual callback.
            return .none
        case .completed(let result):
            self = .idle
            return .delete(result.url)
        default:
            return .none
        }
    }
}
