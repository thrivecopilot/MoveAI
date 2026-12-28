import Foundation

/// When each frame of a video appears, in seconds.
///
/// Phone videos rarely have evenly spaced frames, so the average frame rate alone can
/// be a whole frame off. Until the real times are loaded, an even grid is used.
struct VideoFrameTimes: Equatable {
    /// Start times in ascending order. Empty until loaded.
    var starts: [Double] = []
    var averageFrameRate: Double = 30

    /// Start of the frame on screen at `time`. A frame stays until the next one starts,
    /// so at slow speed a pose for the exact time would run ahead of the picture.
    func frameStart(at time: Double) -> Double {
        // The small offset keeps a time that is just under a frame start in that frame.
        let time = time + 0.001
        guard !starts.isEmpty else {
            guard averageFrameRate > 0 else { return time - 0.001 }
            return (time * averageFrameRate).rounded(.down) / averageFrameRate
        }
        return starts[max(0, firstIndex(after: time) - 1)]
    }

    /// Start of the frame that import extraction picks for a sample time.
    /// Must match `VideoFrameReader.forEachUniformSample`: nearest frame, later one on a tie.
    func sampledFrameStart(for sampleTime: Double) -> Double {
        guard let last = starts.last else { return sampleTime }
        var next = firstIndex(after: sampleTime)
        if next > 0, starts[next - 1] == sampleTime { next -= 1 }
        guard next < starts.count else { return last }
        guard next > 0 else { return starts[0] }
        let previous = starts[next - 1]
        return starts[next] - sampleTime <= sampleTime - previous ? starts[next] : previous
    }

    private func firstIndex(after time: Double) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= time {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
