import Foundation

/// The poses of one video, timed, smoothed and ready to draw at any moment.
///
/// For drawing only. Analyzers use the stored poses, so this never changes a score.
struct PoseTrack {
    /// Poses are extracted from imported videos at this rate.
    static let importedSampleRate: Double = 30

    /// A longer gap between samples is not bridged.
    private static let maxGap = 0.6
    /// How far past the first or last sample a pose is still shown.
    private static let edgeHold = 0.3
    /// Samples further apart than this do not smooth each other.
    private static let smoothingReach = 0.075
    /// Width of the Gaussian, about one frame at 30 fps.
    private static let smoothingSigma = 0.037

    private struct Joint {
        var x: Double
        var y: Double
        var confidence: Float
    }

    private let times: [Double]
    private let frameIndexes: [Int]
    private let names: [String]
    /// `joints[name][sample]`, nil where the joint was not detected.
    private let joints: [[Joint?]]

    /// - Parameters:
    ///   - duration: Length of the video in seconds, or 0 if not known yet.
    ///   - frameTimes: Times of the video's frames. Used for imported videos.
    init(
        poses: [PoseDetectionResult],
        isRecordedLive: Bool,
        duration: Double,
        frameTimes: VideoFrameTimes = VideoFrameTimes()
    ) {
        let times = isRecordedLive
            ? Self.recordedTimes(poses, duration: duration)
            : Self.importedTimes(poses, frameTimes: frameTimes)

        var names: [String] = []
        var indexByName: [String: Int] = [:]
        var joints: [[Joint?]] = []
        for (sample, pose) in poses.enumerated() {
            for keypoint in pose.keypoints {
                let index: Int
                if let known = indexByName[keypoint.name] {
                    index = known
                } else {
                    index = names.count
                    indexByName[keypoint.name] = index
                    names.append(keypoint.name)
                    joints.append(Array(repeating: nil, count: poses.count))
                }
                joints[index][sample] = Joint(
                    x: Double(keypoint.position.x),
                    y: Double(keypoint.position.y),
                    confidence: keypoint.confidence
                )
            }
        }

        self.times = times
        self.frameIndexes = poses.map(\.frameIndex)
        self.names = names
        self.joints = joints.map { Self.smooth($0, times: times) }
    }

    /// Video time of each sample, in ascending order.
    var sampleTimes: [Double] { times }

    /// The pose at a video time, or nil when there is no sample close enough.
    func pose(at seconds: Double) -> PoseDetectionResult? {
        guard let first = times.first, let last = times.last,
              seconds >= first - Self.edgeHold, seconds <= last + Self.edgeHold else {
            return nil
        }

        // `before` is the last sample at or before `seconds`.
        var before = 0
        var after = times.count - 1
        while after - before > 1 {
            let middle = (before + after) / 2
            if times[middle] <= seconds {
                before = middle
            } else {
                after = middle
            }
        }
        // Next to a long gap there is nothing to interpolate, but the frame at its edge was
        // measured, so draw that one alone. Close frames keep the lower of the two confidences,
        // also at exactly one of them: it hides joints that tracking finds for a single frame,
        // which would flicker during playback.
        if times[after] - times[before] > Self.maxGap {
            if seconds <= times[before] {
                after = before
            } else if seconds >= times[after] {
                before = after
            }
        }
        let span = times[after] - times[before]
        guard span <= Self.maxGap else { return nil }
        let fraction = span > 0 ? min(1, max(0, (seconds - times[before]) / span)) : 0

        let keypoints = names.indices.compactMap { index -> PoseKeypoint? in
            guard let joint = Self.interpolate(joints[index][before], joints[index][after], fraction) else {
                return nil
            }
            return PoseKeypoint(
                name: names[index],
                position: CGPoint(x: joint.x, y: joint.y),
                confidence: joint.confidence
            )
        }
        return PoseDetectionResult(
            keypoints: keypoints,
            frameIndex: frameIndexes[fraction < 0.5 ? before : after],
            timestamp: Date(timeIntervalSince1970: seconds)
        )
    }

    // MARK: - Sample times

    /// Import extraction takes the video frame nearest to each point of an even grid, so
    /// the frame number gives the grid time and `frameTimes` the frame it came from.
    /// The stored timestamp is not used: older builds saved it in whole seconds.
    private static func importedTimes(_ poses: [PoseDetectionResult], frameTimes: VideoFrameTimes) -> [Double] {
        let isIncreasing = zip(poses, poses.dropFirst()).allSatisfy { $0.frameIndex < $1.frameIndex }
        return poses.enumerated().map { index, pose in
            frameTimes.sampledFrameStart(
                for: Double(isIncreasing ? pose.frameIndex : index) / importedSampleRate
            )
        }
    }

    /// Camera recordings skip frames while Vision is busy and keep only the newest poses,
    /// so neither the frame number nor the first pose gives a video time. Poses are always
    /// recorded up to the end (turning detection off clears them), so count back from there.
    private static func recordedTimes(_ poses: [PoseDetectionResult], duration: Double) -> [Double] {
        var clock = poses.map { $0.timestamp.timeIntervalSince1970 }
        if clock.count > 1, clock.allSatisfy({ $0 == $0.rounded(.down) }) {
            clock = spreadWholeSeconds(clock)
        }
        // Keep the binary search valid if two results arrived out of order.
        for index in clock.indices.dropFirst() {
            clock[index] = max(clock[index], clock[index - 1])
        }
        guard let first = clock.first, let last = clock.last else { return [] }
        let offset = duration > 0 ? duration - last : -first
        return clock.map { $0 + offset }
    }

    /// Estimates the lost fractions when timestamps were saved in whole seconds.
    private static func spreadWholeSeconds(_ clock: [Double]) -> [Double] {
        var groups: [(second: Double, count: Int)] = []
        for second in clock {
            if groups.last?.second == second {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((second, 1))
            }
        }
        // The first and last second are usually partial, so take the spacing from the others.
        let inner = groups.dropFirst().dropLast().map(\.count).sorted()
        let typicalCount = inner.isEmpty ? groups.map(\.count).max() ?? 1 : inner[inner.count / 2]

        return groups.enumerated().flatMap { index, group -> [Double] in
            let isPartial = index == 0 || index == groups.count - 1
            let step = 1 / Double(isPartial ? max(group.count, typicalCount) : group.count)
            // Recording starts part-way through the first second and runs to its end.
            let start = index == 0 && groups.count > 1
                ? group.second + 1 - Double(group.count) * step
                : group.second
            return (0..<group.count).map { start + (Double($0) + 0.5) * step }
        }
    }

    // MARK: - Smoothing and interpolation

    /// Median of 3 to drop single-frame jumps, then a small Gaussian.
    private static func smooth(_ samples: [Joint?], times: [Double]) -> [Joint?] {
        func neighbor(_ index: Int, of center: Int, in values: [Joint?]) -> Joint? {
            guard values.indices.contains(index),
                  abs(times[index] - times[center]) <= smoothingReach else { return nil }
            return values[index]
        }
        func median(_ a: Double, _ b: Double, _ c: Double) -> Double {
            max(min(a, b), min(max(a, b), c))
        }

        let filtered = samples.indices.map { index -> Joint? in
            guard var joint = samples[index] else { return nil }
            if let previous = neighbor(index - 1, of: index, in: samples),
               let next = neighbor(index + 1, of: index, in: samples) {
                joint.x = median(previous.x, joint.x, next.x)
                joint.y = median(previous.y, joint.y, next.y)
            }
            return joint
        }

        return filtered.indices.map { index -> Joint? in
            guard var joint = filtered[index] else { return nil }
            var x = 0.0, y = 0.0, total = 0.0
            for other in (index - 2)...(index + 2) {
                guard let value = neighbor(other, of: index, in: filtered) else { continue }
                let distance = (times[other] - times[index]) / smoothingSigma
                let weight = exp(-distance * distance / 2)
                x += value.x * weight
                y += value.y * weight
                total += weight
            }
            joint.x = x / total
            joint.y = y / total
            return joint
        }
    }

    /// A joint seen in only one of the two samples is shown while that sample is nearer.
    private static func interpolate(_ a: Joint?, _ b: Joint?, _ fraction: Double) -> Joint? {
        guard let a, let b else { return fraction < 0.5 ? a : b }
        return Joint(
            x: a.x + (b.x - a.x) * fraction,
            y: a.y + (b.y - a.y) * fraction,
            confidence: min(a.confidence, b.confidence)
        )
    }
}
