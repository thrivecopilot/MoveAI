import Foundation

enum MovementQualityDimension: String, CaseIterable, Identifiable {
    case balance
    case depth
    case kneeTracking
    case torsoControl
    case footStability

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balance:
            return "Balance"
        case .depth:
            return "Depth"
        case .kneeTracking:
            return "Knee Tracking"
        case .torsoControl:
            return "Torso Control"
        case .footStability:
            return "Foot Stability"
        }
    }
}

struct TrendsIssueMetadata {
    let impactStatement: String
    let targetGoal: String
    let frequencyRecommendation: String
    let dimensions: [MovementQualityDimension]
}

enum TrendsMappings {
    static func metadata(for kind: MovementIssueKind) -> TrendsIssueMetadata {
        switch kind {
        case .squatHeelsLift:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce depth consistency and shift pressure forward.",
                targetGoal: "Keep full-foot pressure through descent and bottom.",
                frequencyRecommendation: "3x/week before squat sessions",
                dimensions: [.balance, .depth, .footStability]
            )
        case .squatKneeValgus:
            return TrendsIssueMetadata(
                impactStatement: "Can affect knee tracking and load distribution under fatigue.",
                targetGoal: "Track knees over 2nd/3rd toe through the full rep.",
                frequencyRecommendation: "3x/week on lower-body days",
                dimensions: [.kneeTracking, .balance, .footStability]
            )
        case .squatForwardLean:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce bracing quality and transfer load away from quads.",
                targetGoal: "Maintain torso angle and brace out of the hole.",
                frequencyRecommendation: "2-3x/week in warm-up or accessories",
                dimensions: [.torsoControl, .balance]
            )
        case .squatButtWink:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce bottom-position stability and repeatability.",
                targetGoal: "Hit controllable depth with a stable pelvis.",
                frequencyRecommendation: "2-3x/week with tempo/paused work",
                dimensions: [.depth, .torsoControl]
            )
        case .squatHipShift:
            return TrendsIssueMetadata(
                impactStatement: "Can overload one side and reduce force symmetry.",
                targetGoal: "Stay centered with even pressure through both feet.",
                frequencyRecommendation: "3x/week with unilateral accessories",
                dimensions: [.balance, .kneeTracking]
            )
        case .squatBraceLeak:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce trunk stiffness and movement consistency under load.",
                targetGoal: "Create a 360-degree brace before each rep.",
                frequencyRecommendation: "2-3x/week plus pre-set breathing reps",
                dimensions: [.torsoControl]
            )
        case .squatKneesStayedBack:
            return TrendsIssueMetadata(
                impactStatement: "Can limit depth and shift the squat into an inefficient hinge pattern.",
                targetGoal: "Allow controlled knee travel while keeping full-foot contact.",
                frequencyRecommendation: "3x/week in warm-up sets",
                dimensions: [.depth, .footStability]
            )
        case .squatFootCollapse:
            return TrendsIssueMetadata(
                impactStatement: "Can increase instability and contribute to knee drift.",
                targetGoal: "Maintain a stable tripod foot throughout the rep.",
                frequencyRecommendation: "3x/week before lower-body sessions",
                dimensions: [.footStability, .kneeTracking, .balance]
            )
        case .squatDepthTooShallow:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce training stimulus and squat carryover.",
                targetGoal: "Reach repeatable target depth each rep.",
                frequencyRecommendation: "2-3x/week with depth-target drills",
                dimensions: [.depth]
            )
        case .squatIncompleteROM:
            return TrendsIssueMetadata(
                impactStatement: "Can reduce quality per rep and slow skill progression.",
                targetGoal: "Complete full ROM: controlled depth and full stand.",
                frequencyRecommendation: "2-3x/week with tempo control",
                dimensions: [.depth]
            )
        case .squatDepthInconsistent:
            return TrendsIssueMetadata(
                impactStatement: "Can make progress harder to measure and repeat.",
                targetGoal: "Match bottom position consistently rep to rep.",
                frequencyRecommendation: "2-3x/week with paused squat sets",
                dimensions: [.depth, .balance]
            )
        case .squatCameraAngleLimited, .squatCaptureQualityLimited:
            return TrendsIssueMetadata(
                impactStatement: "Limits analysis reliability and trend confidence.",
                targetGoal: "Capture full body from stable side or front angle.",
                frequencyRecommendation: "Every session",
                dimensions: [.balance, .depth, .kneeTracking, .torsoControl, .footStability]
            )
        case .muayThaiAnalysisCoverageLimited:
            return TrendsIssueMetadata(
                impactStatement: "Some requested Muay Thai checks are not yet detectable with current keypoints.",
                targetGoal: "Capture cleaner footage and focus on currently supported checks.",
                frequencyRecommendation: "Every session",
                dimensions: [.balance, .torsoControl]
            )
        // MARK: - Muay Thai
        case .muayThaiJabRearHandDropping:
            return TrendsIssueMetadata(
                impactStatement: "Leaves your chin exposed to counters whenever you throw the jab.",
                targetGoal: "Glue your rear glove to your cheekbone through full jab extension and return.",
                frequencyRecommendation: "3 rounds/session of mirror or bag jab-guard drills",
                dimensions: [.torsoControl, .balance]
            )
        case .muayThaiJabPoorRetraction:
            return TrendsIssueMetadata(
                impactStatement: "Slow or low jab return reduces defensive recovery and combo speed.",
                targetGoal: "Snap the lead hand straight back to your eyebrow on the same line it traveled out.",
                frequencyRecommendation: "3 rounds/session of crisp single-jab retraction drills",
                dimensions: [.torsoControl, .balance]
            )
        case .muayThaiPostureForwardOverBase:
            return TrendsIssueMetadata(
                impactStatement: "Leaning over your lead foot compromises balance and makes you vulnerable to sweeps and counters.",
                targetGoal: "Keep your head stacked over your hips while extending through the shoulder.",
                frequencyRecommendation: "Every shadowboxing warm-up",
                dimensions: [.balance, .torsoControl]
            )
        case .muayThaiCrossNoHipRotation:
            return TrendsIssueMetadata(
                impactStatement: "Arm-only crosses lose knockout power and shorten reach.",
                targetGoal: "Drive rear hip and shoulder through the target while pivoting on the rear ball of the foot.",
                frequencyRecommendation: "3 rounds/session of slow-to-fast cross rotation reps",
                dimensions: [.torsoControl, .footStability]
            )
        case .muayThaiLeadHookArmOnly, .muayThaiLeadHookTooWide:
            return TrendsIssueMetadata(
                impactStatement: "Telegraphs the punch and leaks rotational power from your hips.",
                targetGoal: "Keep a compact elbow frame and turn your torso and lead hip as one unit.",
                frequencyRecommendation: "3 rounds/session on heavy bag or mirror",
                dimensions: [.torsoControl, .balance]
            )
        case .muayThaiRoundhouseNoHipTurnover, .muayThaiRoundhouseNoArmCounterbalance:
            return TrendsIssueMetadata(
                impactStatement: "Limits kick power and makes recovery back to stance slower.",
                targetGoal: "Turn the kicking hip completely over while whipping the same-side arm down for counterbalance.",
                frequencyRecommendation: "3x/week of technical kick-turnover reps",
                dimensions: [.balance, .torsoControl, .footStability]
            )
        case .muayThaiTeepNoKneeChamber, .muayThaiTeepFallingForward:
            return TrendsIssueMetadata(
                impactStatement: "Reduces push-kick power and leaves you off-balance if the opponent steps in.",
                targetGoal: "Chamber the knee high first, thrust the hip forward, and pull back cleanly to stance.",
                frequencyRecommendation: "3 rounds/session of controlled teep balance drills",
                dimensions: [.balance, .kneeTracking]
            )
        case .muayThaiStraightKneeTravelVertical, .muayThaiStraightKneeNoHipThrust:
            return TrendsIssueMetadata(
                impactStatement: "Turns a piercing knee into an upward brush with much less stopping force.",
                targetGoal: "Drive the hips forward through the target while pulling shoulders slightly back.",
                frequencyRecommendation: "2-3x/week of bag knee-thrust sets",
                dimensions: [.torsoControl, .balance]
            )
        case .muayThaiHorizontalElbowTooWide, .muayThaiHorizontalElbowNoBodyRotation:
            return TrendsIssueMetadata(
                impactStatement: "Wide, arm-driven elbows arrive late and sacrifice close-range power.",
                targetGoal: "Rotate hips and shoulders sharply while keeping the opposite guard hand glued to your face.",
                frequencyRecommendation: "2-3x/week of shadowboxing elbow mechanics",
                dimensions: [.torsoControl, .balance]
            )
        case .muayThaiMovementCrossingFeet:
            return TrendsIssueMetadata(
                impactStatement: "Crossing feet narrows your base and makes you easy to knock off balance.",
                targetGoal: "Move the foot closest to your direction of travel first and maintain stance width.",
                frequencyRecommendation: "2 rounds/session of lateral footwork drills",
                dimensions: [.footStability, .balance]
            )
        // MARK: - Running
        case .runningLowCadence:
            return TrendsIssueMetadata(
                impactStatement: "Lower step turnover increases ground contact time and impact forces per stride.",
                targetGoal: "Gradually lift cadence by 5% with quick, light steps under your center of mass.",
                frequencyRecommendation: "2x/week using 2-minute metronome strides",
                dimensions: [.footStability, .balance]
            )
        case .runningExcessiveForwardLean:
            return TrendsIssueMetadata(
                impactStatement: "Bending at the waist restricts hip extension and fatigues the lower back.",
                targetGoal: "Run tall with a slight forward lean originating from the ankles, not the waist.",
                frequencyRecommendation: "Every easy run warm-up",
                dimensions: [.torsoControl, .balance]
            )
        case .runningExcessiveVerticalOscillation:
            return TrendsIssueMetadata(
                impactStatement: "Excess vertical bounce wastes energy and increases landing impact.",
                targetGoal: "Keep your head level and channel energy forward rather than upward.",
                frequencyRecommendation: "2x/week of quick-step strides",
                dimensions: [.balance, .footStability]
            )
        case .runningAsymmetricStride:
            return TrendsIssueMetadata(
                impactStatement: "Left-right stride imbalance can overload one side over higher mileage.",
                targetGoal: "Build even single-leg strength and symmetrical push-off on both sides.",
                frequencyRecommendation: "2-3x/week of unilateral strength work",
                dimensions: [.balance, .kneeTracking]
            )
        case .runningOverstriding:
            return TrendsIssueMetadata(
                impactStatement: "Landing far ahead of your hips creates braking forces and extra knee load.",
                targetGoal: "Land softly with your foot closer beneath your hips and a slight knee bend.",
                frequencyRecommendation: "2x/week of cadence and posture cues",
                dimensions: [.footStability, .kneeTracking]
            )
        default:
            return TrendsIssueMetadata(
                impactStatement: "A recurring movement pattern is reducing form quality.",
                targetGoal: "Improve control in this movement pattern.",
                frequencyRecommendation: "2-3x/week",
                dimensions: [.balance]
            )
        }
    }

    static func dimensions(for kind: MovementIssueKind) -> [MovementQualityDimension] {
        metadata(for: kind).dimensions
    }

    static func impactStatement(for kind: MovementIssueKind) -> String {
        metadata(for: kind).impactStatement
    }

    static func targetGoal(for kind: MovementIssueKind) -> String {
        metadata(for: kind).targetGoal
    }

    static func frequencyRecommendation(for kind: MovementIssueKind) -> String {
        metadata(for: kind).frequencyRecommendation
    }
}
