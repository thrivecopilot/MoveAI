import CoreGraphics
import Foundation

/// Finds punches and kicks by how far a limb reaches, not by how fast it moves.
///
/// A punch is fast twice, on the way out and on the way back, so counting bursts of speed
/// counts most punches at least twice. Reaching out happens once. Every distance is in
/// torso lengths (shoulders to hips), so it doesn't matter how big the person is.
enum MuayThaiStrikeFinder {
    enum Side {
        case left, right
        var opposite: Side { self == .left ? .right : .left }
    }

    struct Strike {
        let frame: Int
        let side: Side
        /// A knee strike: the leg came up with the shin hanging down.
        var isKnee = false
    }

    struct Strikes {
        var punches: [Strike] = []
        var kicks: [Strike] = []
        /// The side nearer the target. Nil if the camera angle doesn't show it.
        var leadSide: Side?

        var isEmpty: Bool { punches.isEmpty && kicks.isEmpty }
    }

    /// Frames to judge before and after a strike. The hips turn well before a kick lands,
    /// so the shorter window made good kicks look as if the hips never turned.
    static let punchWindow = 6
    static let kickWindow = 12

    // Measured on 19 side-view clips at 30 frames a second. A straight arm reaches about 1.0
    // torso lengths. The guard hand moving while the other hand punches reaches 0.68 at most.
    private static let minPunchReach = 0.70
    private static let minPunchReturn = 0.20
    private static let minPunchGap = 10
    /// Peaks this close together are one punch, with the other arm swinging along.
    private static let sameMomentFrames = 6
    /// How much higher one ankle is than the other.
    private static let minKickHeight = 0.60
    private static let minKickReturn = 0.30
    private static let minKickGap = 15
    /// Drop from knee to foot, as a share of the shin. It was 0.31 at most in 25 roundhouse kicks.
    private static let kneeStrikeShinDrop = 0.60
    /// The arms swing out for balance around a kick.
    private static let kickSwingFrames = 15
    private static let kickWindupFrames = 24
    private static let fullReach = 0.98

    /// `aspect` is the video's width divided by its height. Joint positions are shares of
    /// the picture, so without it a sideways reach looks too long in an upright video.
    static func find(in poses: [PoseDetectionResult], aspect: Double?) -> Strikes {
        guard poses.count >= 6 else { return Strikes() }
        let frames = poses.map { Frame(pose: $0, aspect: CGFloat(aspect ?? 1)) }
        guard let torso = median(frames.compactMap(\.torso)), torso > 0.01 else { return Strikes() }

        var strikes = Strikes()
        let ankleGap = fillingGaps(frames.map { frame in
            frame.point(.leftAnkle).flatMap { left in
                frame.point(.rightAnkle).map { Double(left.y - $0.y) / torso }
            }
        })
        strikes.kicks = peaks(
            in: smoothed(ankleGap.map(abs), radius: 1),
            above: minKickHeight, returning: minKickReturn, gap: minKickGap
        ).map { frame in
            let side: Side = ankleGap[frame] > 0 ? .left : .right
            return Strike(frame: frame, side: side, isKnee: isShinHanging(side, in: frames[frame]))
        }

        let left = armReach(.left, frames: frames, torso: torso)
        let right = armReach(.right, frames: frames, torso: torso)
        // When both arms reach out together, the arm that reaches further over the whole clip is punching.
        let mainSide: Side = percentile(left, 0.95) > percentile(right, 0.95) ? .left : .right
        let punchFrames: [Side: [Int]] = [
            .left: peaks(in: left, above: minPunchReach, returning: minPunchReturn, gap: minPunchGap),
            .right: peaks(in: right, above: minPunchReach, returning: minPunchReturn, gap: minPunchGap),
        ]
        for (side, reach) in [(Side.left, left), (.right, right)] {
            for frame in punchFrames[side] ?? [] {
                let isKickSwing = strikes.kicks.contains { kick in
                    let distance = abs(kick.frame - frame)
                    return distance <= kickSwingFrames || (distance <= kickWindupFrames && reach[frame] < fullReach)
                }
                let isSwingingAlong = side != mainSide
                    && (punchFrames[side.opposite] ?? []).contains { abs($0 - frame) <= sameMomentFrames }
                if !isKickSwing && !isSwingingAlong { strikes.punches.append(Strike(frame: frame, side: side)) }
            }
        }
        strikes.punches.sort { $0.frame < $1.frame }
        strikes.leadSide = leadSide(frames: frames, punches: strikes.punches, torso: torso)
        return strikes
    }

    /// The front foot is the one nearer to where the punches go.
    private static func leadSide(frames: [Frame], punches: [Strike], torso: Double) -> Side? {
        let directions = punches.compactMap { punch -> Double? in
            let (wrist, shoulder): (BodyJoint, BodyJoint) = punch.side == .left ? (.leftWrist, .leftShoulder) : (.rightWrist, .rightShoulder)
            guard let hand = frames[punch.frame].point(wrist), let start = frames[punch.frame].point(shoulder) else { return nil }
            return Double(hand.x - start.x) / torso
        }
        let feet = frames.compactMap { frame -> Double? in
            guard let left = frame.point(.leftAnkle), let right = frame.point(.rightAnkle) else { return nil }
            return Double(left.x - right.x) / torso
        }
        guard let direction = median(directions), abs(direction) >= 0.4,
              let footGap = median(feet), abs(footGap) >= 0.25 else { return nil }
        return direction * footGap > 0 ? .left : .right
    }

    private struct Frame {
        let points: [String: CGPoint]

        init(pose: PoseDetectionResult, aspect: CGFloat) {
            points = Dictionary(pose.keypoints.map { ($0.name, CGPoint(x: $0.position.x * aspect, y: $0.position.y)) }, uniquingKeysWith: { first, _ in first })
        }

        func point(_ joint: BodyJoint) -> CGPoint? { points[joint.rawValue] }

        var torso: Double? {
            guard let leftShoulder = point(.leftShoulder), let rightShoulder = point(.rightShoulder),
                  let leftHip = point(.leftHip), let rightHip = point(.rightHip) else { return nil }
            return PoseAnalysisHelpers.distance(
                from: PoseAnalysisHelpers.midpoint(leftShoulder, rightShoulder),
                to: PoseAnalysisHelpers.midpoint(leftHip, rightHip)
            )
        }
    }

    private static func isShinHanging(_ side: Side, in frame: Frame) -> Bool {
        guard let knee = frame.point(side == .left ? .leftKnee : .rightKnee),
              let ankle = frame.point(side == .left ? .leftAnkle : .rightAnkle) else { return false }
        return Double(knee.y - ankle.y) > kneeStrikeShinDrop * PoseAnalysisHelpers.distance(from: knee, to: ankle)
    }

    private static func armReach(_ side: Side, frames: [Frame], torso: Double) -> [Double] {
        let wrist: BodyJoint = side == .left ? .leftWrist : .rightWrist
        let shoulder: BodyJoint = side == .left ? .leftShoulder : .rightShoulder
        return smoothed(fillingGaps(frames.map { frame in
            guard let hand = frame.point(wrist), let start = frame.point(shoulder) else { return nil }
            return PoseAnalysisHelpers.distance(from: start, to: hand) / torso
        }), radius: 2)
    }

    private static func peaks(in signal: [Double], above threshold: Double, returning minReturn: Double, gap: Int) -> [Int] {
        guard signal.count >= 3 else { return [] }
        var found: [Int] = []
        for index in 1..<(signal.count - 1) where signal[index] >= threshold {
            let neighbors = signal[max(0, index - 2)...min(signal.count - 1, index + 2)]
            guard signal[index] >= neighbors.max() ?? 0 else { continue }
            if let last = found.last {
                let valley = signal[last...index].min() ?? 0
                if index - last < gap || min(signal[last], signal[index]) - valley < minReturn {
                    if signal[index] > signal[last] { found[found.count - 1] = index }
                    continue
                }
            }
            found.append(index)
        }
        // A limb that is just held out never reached or came back, so it isn't a strike.
        return found.enumerated().filter { order, peak in
            let start = order > 0 ? found[order - 1] : 0
            let end = order + 1 < found.count ? found[order + 1] : signal.count - 1
            return signal[peak] - (signal[start...end].min() ?? 0) >= minReturn
        }.map(\.element)
    }

    private static func fillingGaps(_ values: [Double?]) -> [Double] {
        var last = values.compactMap { $0 }.first ?? 0
        return values.map { value in
            last = value ?? last
            return last
        }
    }

    private static func smoothed(_ values: [Double], radius: Int) -> [Double] {
        values.indices.map { index in
            let window = values[max(0, index - radius)...min(values.count - 1, index + radius)]
            return window.reduce(0, +) / Double(window.count)
        }
    }

    private static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : percentile(values, 0.5)
    }

    private static func percentile(_ values: [Double], _ share: Double) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[Int((share * Double(sorted.count - 1)).rounded())]
    }
}
