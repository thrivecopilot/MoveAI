import Foundation

/// Decides which seek to run while a finger drags the timeline.
///
/// AVPlayer cancels a seek when a new one starts, so a fast drag that seeks on every
/// touch never shows a frame. This keeps one seek in flight and remembers only the
/// newest target, which runs when the current seek ends.
struct SeekQueue {
    struct Request: Equatable {
        let time: Double
        /// True for the end of a drag and for jumps. False while dragging.
        let isExact: Bool
    }

    private(set) var inFlight: Request?
    private(set) var pending: Request?

    var isSeeking: Bool { inFlight != nil }

    /// Returns the seek to start now, or nil if one is already in flight.
    mutating func request(_ request: Request) -> Request? {
        guard let inFlight else {
            self.inFlight = request
            return request
        }
        pending = request == inFlight ? nil : request
        return nil
    }

    /// Call when the seek in flight ends. Returns the next seek to start, if any.
    mutating func finish() -> Request? {
        inFlight = pending
        pending = nil
        return inFlight
    }
}
