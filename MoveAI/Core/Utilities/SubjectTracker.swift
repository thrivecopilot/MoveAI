import CoreGraphics
import Foundation

/// Picks the person being filmed when other people are in the picture.
///
/// Vision lists the people it finds in no useful order, and a barbell plate can hide half
/// of the lifter while someone behind them is in full view. So people are followed from
/// frame to frame, and the main one is chosen over the whole clip.
enum SubjectTracker {
    /// The longest a person can be missing and still be picked up again directly.
    private static let maxGapSeconds = 1.0
    /// Frames compared on each side of a gap when joining two tracks.
    private static let seamFrames = 5

    /// The main person's keypoints in every frame. Frames without them are empty.
    /// - Parameters:
    ///   - frames: Everyone found in each frame, in time order.
    ///   - aspectRatio: Displayed width / height of the picture.
    static func mainSubject(
        in frames: [[[PoseKeypoint]]],
        aspectRatio: Double,
        frameRate: Double
    ) -> [[PoseKeypoint]] {
        let tracks = makeTracks(frames, aspectRatio: aspectRatio, frameRate: frameRate)
        var result = [[PoseKeypoint]](repeating: [], count: frames.count)
        for entry in mainTrack(tracks, frameRate: frameRate) {
            result[entry.frame] = frames[entry.frame][entry.person]
        }
        return result
    }

    // MARK: - Tracks

    private struct Entry {
        let frame: Int
        let person: Int
        let body: BodyOutline
    }

    private typealias Track = [Entry]

    private static func makeTracks(
        _ frames: [[[PoseKeypoint]]],
        aspectRatio: Double,
        frameRate: Double
    ) -> [Track] {
        var tracks: [Track] = []
        var open: [Int] = []

        for (frame, people) in frames.enumerated() {
            open.removeAll { Double(frame - tracks[$0].last!.frame) > maxGapSeconds * frameRate }

            let bodies = people.map { BodyOutline($0, aspectRatio: aspectRatio) }
            var pairs: [(cost: Double, track: Int, person: Int)] = []
            for track in open {
                let last = tracks[track].last!
                let gap = Double(frame - last.frame) / frameRate
                for (person, body) in bodies.enumerated() {
                    guard let body, let cost = last.body.matchCost(to: body, gapSeconds: gap) else { continue }
                    pairs.append((cost, track, person))
                }
            }

            // Closest pairs first; each track and each person is used once.
            var usedTracks: Set<Int> = []
            var usedPeople: Set<Int> = []
            for pair in pairs.sorted(by: { $0.cost < $1.cost })
            where !usedTracks.contains(pair.track) && !usedPeople.contains(pair.person) {
                usedTracks.insert(pair.track)
                usedPeople.insert(pair.person)
                tracks[pair.track].append(Entry(frame: frame, person: pair.person, body: bodies[pair.person]!))
            }
            for (person, body) in bodies.enumerated() where !usedPeople.contains(person) {
                guard let body else { continue }
                open.append(tracks.count)
                tracks.append([Entry(frame: frame, person: person, body: body)])
            }
        }
        return tracks
    }

    /// The largest, clearest and longest-seen track, plus the pieces of the same person
    /// from before and after it was lost.
    private static func mainTrack(_ tracks: [Track], frameRate: Double) -> Track {
        func weight(_ track: Track) -> Double {
            track.reduce(0) { $0 + $1.body.size * $1.body.confidence }
        }
        let ranked = tracks.sorted { weight($0) > weight($1) }
        guard var main = ranked.first else { return [] }
        var others = Array(ranked.dropFirst())

        while true {
            var best: (isPiece: Bool, cost: Double, index: Int)?
            for (index, other) in others.enumerated() {
                let piece = pieceCost(main, other)
                guard let cost = piece ?? joinCost(main, other, frameRate: frameRate) else { continue }
                // Pieces first: they are known to be the same person, a match across a gap only seems to be.
                let isPiece = piece != nil
                if best == nil || (isPiece && !best!.isPiece) || (isPiece == best!.isPiece && cost < best!.cost) {
                    best = (isPiece, cost, index)
                }
            }
            guard let best else { return main }
            main = merged(main, others.remove(at: best.index))
        }
    }

    /// Both tracks in time order. Where both have the person, the larger and clearer piece is kept.
    private static func merged(_ main: Track, _ other: Track) -> Track {
        let byFrame = Dictionary<Int, Entry>((main + other).map { ($0.frame, $0) }) { a, b in
            a.body.size * a.body.confidence >= b.body.size * b.body.confidence ? a : b
        }
        return byFrame.values.sorted { $0.frame < $1.frame }
    }

    /// How well two tracks seen at the same time fit together as one person, or nil when they are
    /// two people.
    ///
    /// Vision sometimes reports one body as two, the upper body and the legs, for a frame or two.
    /// Each half can then carry on as a track of its own. Every frame with both must show such a
    /// split: no joint in two places, and both halves part of a body seen whole just before or after.
    private static func pieceCost(_ main: Track, _ other: Track) -> Double? {
        let mainByFrame = Dictionary(uniqueKeysWithValues: main.map { ($0.frame, $0.body) })
        var worst: Double?
        for entry in other {
            guard let body = mainByFrame[entry.frame] else { continue }
            guard !body.isElsewhere(than: entry.body) else { return nil }
            let jointCount = max(body.joints.count, entry.body.joints.count)
            let costs = (main + other).compactMap { whole -> Double? in
                guard whole.frame != entry.frame, abs(whole.frame - entry.frame) <= seamFrames,
                      whole.body.joints.count > jointCount,
                      let a = whole.body.matchCost(to: body, gapSeconds: 0),
                      let b = whole.body.matchCost(to: entry.body, gapSeconds: 0) else { return nil }
                return max(a, b)
            }
            guard let cost = costs.min() else { return nil }
            worst = max(worst ?? 0, cost)
        }
        return worst
    }

    /// How well `other` fits into a gap in `main`, or nil when it is someone else.
    private static func joinCost(_ main: Track, _ other: Track, frameRate: Double) -> Double? {
        let start = other.first!.frame, end = other.last!.frame
        // Seen at the same time, and not as two pieces of one body, so two people.
        guard !main.contains(where: { $0.frame >= start && $0.frame <= end }) else { return nil }

        let before = main.filter { $0.frame < start }.suffix(seamFrames)
        let after = main.filter { $0.frame > end }.prefix(seamFrames)
        var costs: [Double] = []
        if !before.isEmpty {
            costs.append(seamCost(before, other.prefix(seamFrames), frameRate: frameRate))
        }
        if !after.isEmpty {
            costs.append(seamCost(other.suffix(seamFrames), after, frameRate: frameRate))
        }
        guard let cost = costs.max(), cost.isFinite else { return nil }
        return cost
    }

    /// The best match across a gap. Trying a few frames on each side keeps one badly read
    /// frame from splitting a person in two.
    private static func seamCost(_ earlier: ArraySlice<Entry>, _ later: ArraySlice<Entry>, frameRate: Double) -> Double {
        var best = Double.infinity
        for a in earlier {
            for b in later {
                let gap = Double(b.frame - a.frame) / frameRate
                best = min(best, a.body.matchCost(to: b.body, gapSeconds: gap) ?? .infinity)
            }
        }
        return best
    }
}

/// Follows one person while recording, when the rest of the clip is not known yet.
struct LiveSubjectTracker {
    /// Someone else is followed once the current person has been gone this long.
    static let lostSeconds = 1.0
    /// Someone this much larger takes over when they stay for `takeoverSeconds`.
    static let takeoverSize = 1.5
    static let takeoverSeconds = 0.5

    private struct Seen {
        var body: BodyOutline
        var time: Double
    }

    private var subject: Seen?
    /// Fades slowly, so a half-hidden person does not look small at once.
    private var subjectSize = 0.0
    private var challenger: Seen?
    private var challengerSince = 0.0

    /// Index of the person to follow, or nil while they are out of sight.
    mutating func pick(from people: [[PoseKeypoint]], aspectRatio: Double, at time: Double) -> Int? {
        let bodies = people.enumerated().compactMap { index, person in
            BodyOutline(person, aspectRatio: aspectRatio).map { (index: index, body: $0) }
        }
        let largest = bodies.max { $0.body.size < $1.body.size }

        guard let current = subject, time - current.time <= Self.lostSeconds else {
            return follow(largest, at: time)
        }

        let match = Self.closest(to: current, in: bodies, at: time)
        if let match {
            let elapsed = max(0, time - current.time)
            subject = Seen(body: match.body, time: time)
            subjectSize = max(match.body.size, subjectSize * (1 - 0.3 * min(1, elapsed)))
        }

        guard let largest, largest.index != match?.index,
              largest.body.size > subjectSize * Self.takeoverSize else {
            challenger = nil
            return match?.index
        }
        let isSameChallenger = challenger.map {
            $0.body.matchCost(to: largest.body, gapSeconds: time - $0.time) != nil
        } ?? false
        if !isSameChallenger {
            challengerSince = time
        }
        challenger = Seen(body: largest.body, time: time)
        if time - challengerSince >= Self.takeoverSeconds {
            return follow(largest, at: time)
        }
        return match?.index
    }

    private mutating func follow(_ person: (index: Int, body: BodyOutline)?, at time: Double) -> Int? {
        challenger = nil
        subject = person.map { Seen(body: $0.body, time: time) }
        subjectSize = person?.body.size ?? 0
        return person?.index
    }

    private static func closest(
        to seen: Seen,
        in bodies: [(index: Int, body: BodyOutline)],
        at time: Double
    ) -> (index: Int, body: BodyOutline)? {
        bodies
            .compactMap { person in
                seen.body.matchCost(to: person.body, gapSeconds: time - seen.time).map { (person, $0) }
            }
            .min { $0.1 < $1.1 }?.0
    }
}

/// Where a body is and how big it is, in units of the picture's height.
struct BodyOutline {
    let joints: [String: CGPoint]
    /// Diagonal of the box around the joints.
    let size: Double
    /// Mean joint confidence.
    let confidence: Double

    init?(_ keypoints: [PoseKeypoint], aspectRatio: Double) {
        guard keypoints.count >= 3 else { return nil }
        var joints: [String: CGPoint] = [:]
        for keypoint in keypoints {
            joints[keypoint.name] = CGPoint(x: keypoint.position.x * aspectRatio, y: keypoint.position.y)
        }
        let xs = joints.values.map(\.x), ys = joints.values.map(\.y)
        self.joints = joints
        self.size = Double(hypot(xs.max()! - xs.min()!, ys.max()! - ys.min()!))
        self.confidence = keypoints.reduce(0) { $0 + Double($1.confidence) } / Double(keypoints.count)
        guard size > 0 else { return nil }
    }

    /// 0 when `other` is in the same place at the same size, nil when it can't be the same
    /// person. Compares only joints seen both times, because a body can be half hidden.
    func matchCost(to other: BodyOutline, gapSeconds: Double) -> Double? {
        // Seen from the side, Vision often swaps left and right between two frames.
        let straight = movement(to: other.joints)
        let swapped = movement(to: Dictionary(uniqueKeysWithValues: other.joints.map { (Self.mirrored($0.key), $0.value) }))
        guard let closest = [straight, swapped].compactMap({ $0 }).min(by: { $0.distance < $1.distance }) else {
            return nil
        }

        let distance = closest.distance / max(size, other.size)
        let gap = min(1, max(0, gapSeconds))
        guard distance < 0.2 + 0.35 * gap, closest.scale < 0.5 else { return nil }

        let missing = 1 - Double(closest.count) / Double(max(joints.count, other.joints.count))
        return distance + 0.3 * closest.scale + 0.1 * missing
    }

    /// Whether both put the same joints in different places, as two people do. For two bodies in one
    /// frame. A couple of joints may differ, because Vision guesses where a body is cut in two.
    func isElsewhere(than other: BodyOutline) -> Bool {
        let limit = 0.05 * max(size, other.size)
        let apart = joints.filter { name, point in
            other.joints[name].map { Double(hypot($0.x - point.x, $0.y - point.y)) > limit } ?? false
        }
        return apart.count >= 3
    }

    /// How far the typical joint moved, and how much the body grew or shrank. The median
    /// keeps a fast hand or one misplaced joint from deciding.
    private func movement(to other: [String: CGPoint]) -> (distance: Double, scale: Double, count: Int)? {
        let pairs = joints.compactMap { name, point in other[name].map { (point, $0) } }
        guard pairs.count >= 3 else { return nil }
        let distances = pairs.map { Double(hypot($0.x - $1.x, $0.y - $1.y)) }.sorted()
        let mySpread = Self.spread(pairs.map { $0.0 })
        let otherSpread = Self.spread(pairs.map { $0.1 })
        guard mySpread > 0, otherSpread > 0 else { return nil }
        return (distances[distances.count / 2], abs(log(mySpread / otherSpread)), pairs.count)
    }

    private static func mirrored(_ name: String) -> String {
        if name.hasPrefix("left") { return "right" + name.dropFirst(4) }
        if name.hasPrefix("right") { return "left" + name.dropFirst(5) }
        return name
    }

    private static func spread(_ points: [CGPoint]) -> Double {
        let count = Double(points.count)
        let x = points.reduce(0) { $0 + Double($1.x) } / count
        let y = points.reduce(0) { $0 + Double($1.y) } / count
        return (points.reduce(0) { $0 + pow(Double($1.x) - x, 2) + pow(Double($1.y) - y, 2) } / count).squareRoot()
    }
}
