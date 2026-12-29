import CoreGraphics
import Foundation

/// Faults that show in where a hand or hip is at one moment of a punch, compared over the
/// whole clip: a rear hand that leaves the face during the jab, and hips that stop short on
/// the cross. One punch can look wrong because a joint was misread, so a fault needs most of
/// them.
///
/// Measured on 14 labelled side-view clips of one person. Only used when the fighter is seen
/// from the side.
struct MuayThaiPunchHabits {
    enum Finding {
        case fine, fault, notMeasured
        /// It happened, but not on enough punches to call it a fault or to say all is well.
        case nowAndThen
    }

    /// Torso lengths from the nose back to the rear hand when the jab lands. It was 0.46 to
    /// 0.59 with the hand pulled back, and 0.37 at most on two clips of clean jabs.
    private static let pulledBackDistance = 0.45
    /// How much of the hips' width still shows from the side when the cross lands, as a share
    /// of the width in the guard. Zero or less means the hips face the target. Good crosses
    /// were all below zero, and crosses thrown with the arm mostly 0.5 to 0.8.
    private static let shortTurnShare = 0.4
    private static let minPunches = 2

    private var rearHandPulledBack: [Int: Bool] = [:]
    private var hipsStoppedShort: [Int: Bool] = [:]

    func finding(_ kind: MovementIssueKind, attempt: Int) -> Finding {
        let found: [Int: Bool]
        switch kind {
        case .muayThaiJabRearHandDropping:
            // Without a measurement the other guard check still counts.
            guard rearHandPulledBack[attempt] != nil else { return .fine }
            found = rearHandPulledBack
        case .muayThaiCrossNoHipRotation:
            found = hipsStoppedShort
        default:
            return .fine
        }
        guard let isWrong = found[attempt] else { return .notMeasured }
        guard isWrong else { return .fine }
        let wrong = found.values.filter { $0 }.count
        return wrong >= Self.minPunches && wrong * 2 >= found.count ? .fault : .nowAndThen
    }

    /// `aspect` is the video's width divided by its height. Without it a distance across the
    /// picture can't be compared with the torso, so the rear hand isn't measured.
    static func find(
        poses: [PoseDetectionResult], attempts: [MuayThaiClassifiedAttempt], stance: FightStance, aspect: Double?
    ) -> MuayThaiPunchHabits {
        var habits = MuayThaiPunchHabits()
        let lead = stance == .orthodox ? "left" : "right", rear = stance == .orthodox ? "right" : "left"
        func point(_ name: String, _ frame: Int) -> CGPoint? {
            guard poses.indices.contains(frame) else { return nil }
            return PoseAnalysisHelpers.extractKeypoint(name, from: poses[frame])?.position
        }
        func gap(_ joint: String, _ frame: Int) -> Double? {
            guard let front = point(lead + joint, frame), let back = point(rear + joint, frame) else { return nil }
            return Double(front.x - back.x)
        }
        // From the side the feet are far apart and the hips are not. From the front this can't be read.
        guard let feet = median(poses.indices.compactMap { gap("Ankle", $0) }),
              let hips = median(poses.indices.compactMap { gap("Hip", $0).map(abs) }),
              abs(feet) >= 1.5 * hips, abs(feet) > 0.01 else { return habits }
        let forward = feet > 0 ? 1.0 : -1.0

        let torso = aspect.flatMap { aspect in
            median(poses.indices.compactMap { frame -> Double? in
                guard let a = point("leftShoulder", frame), let b = point("rightShoulder", frame),
                      let c = point("leftHip", frame), let d = point("rightHip", frame) else { return nil }
                return hypot(Double(a.x + b.x - c.x - d.x) / 2 * aspect, Double(a.y + b.y - c.y - d.y) / 2)
            })
        }

        for (index, item) in attempts.enumerated() {
            let peak = item.attempt.peakFrame
            switch item.technique {
            case .jab:
                guard let aspect, let torso, torso > 0.01 else { continue }
                let behind = [peak, peak + 1, peak - 1].lazy.compactMap { frame -> Double? in
                    guard let nose = point("nose", frame), let hand = point(rear + "Wrist", frame) else { return nil }
                    return forward * Double(nose.x - hand.x) * aspect / torso
                }.first
                if let behind { habits.rearHandPulledBack[index] = behind > pulledBackDistance }
            case .cross:
                guard let guardWidth = median(((peak - 16)...(peak - 10)).compactMap { gap("Hip", $0).map { $0 * forward } }),
                      guardWidth >= 0.5 * hips,
                      let turned = ((peak - 2)...(peak + 4)).compactMap({ gap("Hip", $0).map { $0 * forward } }).min() else { continue }
                habits.hipsStoppedShort[index] = turned > shortTurnShare * guardWidth
            default:
                continue
            }
        }
        return habits
    }

    private static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}
