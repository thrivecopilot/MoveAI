import Foundation

/// The words for one fault: what went wrong, what to think about, and what to do about it.
///
/// Written to be read from a phone on the floor between sets. `MovementCueCatalog` keeps
/// the longer explanation, the drills and the coaching detail.
struct CoachLines: Equatable {
    /// "Hips stop too high"
    let fault: String
    /// "Sit until your hips pass your knees". Empty when there is nothing useful to say.
    let cue: String
    /// "Sit lower today"
    let action: String

    static func lines(for kind: MovementIssueKind) -> CoachLines? {
        if let lines = written[kind] { return lines }
        guard let entry = MovementCueCatalog.entry(for: kind) else { return nil }
        return CoachLines(fault: entry.headline, cue: entry.quickFix, action: entry.headline)
    }

    private static let written: [MovementIssueKind: CoachLines] = [
        // Squat
        .squatDepthTooShallow: .init(
            fault: "Hips stop too high", cue: "Sit until your hips pass your knees", action: "Sit lower today"),
        .squatKneeValgus: .init(
            fault: "Knees cave in", cue: "Push your knees out over your toes", action: "Push your knees out"),
        .squatHeelsLift: .init(
            fault: "Heels come up", cue: "Keep your whole foot heavy on the floor", action: "Keep your heels down"),
        .squatForwardLean: .init(
            fault: "Chest tips forward", cue: "Big breath, then keep your chest up", action: "Keep your chest up"),
        .squatButtWink: .init(
            fault: "Hips tuck at the bottom", cue: "Stop just before your hips tuck under", action: "Own the bottom"),
        .squatHipShift: .init(
            fault: "Hips shift sideways", cue: "Push evenly through both feet", action: "Stay centered"),
        .squatBraceLeak: .init(
            fault: "Core goes loose", cue: "Breathe into your belly before you go down", action: "Brace first"),
        .squatKneesStayedBack: .init(
            fault: "Knees stay back", cue: "Let your knees travel over your toes", action: "Let your knees go forward"),
        .squatFootCollapse: .init(
            fault: "Feet roll in", cue: "Grip the floor and keep your big toe down", action: "Grip the floor"),
        .squatIncompleteROM: .init(
            fault: "Reps get cut short", cue: "All the way down, all the way up", action: "Finish every rep"),
        .squatDepthInconsistent: .init(
            fault: "Depth keeps changing", cue: "Hit the same spot every rep", action: "Same depth every rep"),
        .squatCaptureQualityLimited: .init(
            fault: "Not enough visible", cue: "Film again in good light with your whole body in frame", action: "Film again"),
        .squatCameraAngleLimited: .init(
            fault: "Hard to see from here", cue: "Film side-on with your whole body in frame", action: "Move the camera"),

        // Running
        .runningLowCadence: .init(
            fault: "Steps are too slow", cue: "Shorter steps, a little quicker", action: "Quicken your steps"),
        .runningExcessiveForwardLean: .init(
            fault: "Bent at the waist", cue: "Run tall and lean from your ankles", action: "Run tall"),
        .runningExcessiveVerticalOscillation: .init(
            fault: "Too much bounce", cue: "Push back, not up", action: "Stay level"),
        .runningAsymmetricStride: .init(
            fault: "Uneven stride", cue: "Match your left and right steps", action: "Even out your stride"),
        .runningOverstriding: .init(
            fault: "Feet land too far ahead", cue: "Land with your foot under your hips", action: "Land under your hips"),
        .runningCaptureQualityLimited: .init(
            fault: "Hard to see from here", cue: "Film side-on with your whole body in frame", action: "Move the camera"),

        // Muay Thai
        .muayThaiJabRearHandDropping: .init(
            fault: "Rear hand leaves your face", cue: "Keep your rear hand on your cheek", action: "Keep your guard up"),
        .muayThaiPostureForwardOverBase: .init(
            fault: "Leaning over your front foot", cue: "Keep your head over your hips", action: "Stay over your base"),
        .muayThaiJabPoorRetraction: .init(
            fault: "Jab comes back slow", cue: "Snap it straight back to your guard", action: "Snap the jab back"),
        .muayThaiCrossNoHipRotation: .init(
            fault: "Hips stop short", cue: "Turn your hip through the punch", action: "Turn your hips"),
        .muayThaiCrossRearHeelNotPivoting: .init(
            fault: "Back foot stays flat", cue: "Turn your back heel out as you punch", action: "Pivot your back foot"),
        .muayThaiLeadHookArmOnly: .init(
            fault: "Hook is all arm", cue: "Throw the hook with your hips", action: "Hook with your hips"),
        .muayThaiLeadHookTooWide: .init(
            fault: "Hook swings wide", cue: "Keep your elbow bent and tight", action: "Tighten your hook"),
        .muayThaiRoundhouseNoSupportFootPivot: .init(
            fault: "Standing foot stays put", cue: "Turn your standing heel to the target", action: "Pivot your standing foot"),
        .muayThaiRoundhouseNoHipTurnover: .init(
            fault: "Hip doesn't roll over", cue: "Turn your hip over as you kick", action: "Roll your hip over"),
        .muayThaiRoundhouseKickingWithFoot: .init(
            fault: "Landing with your foot", cue: "Step in and land with your shin", action: "Kick with your shin"),
        .muayThaiRoundhouseNoArmCounterbalance: .init(
            fault: "Arm doesn't swing", cue: "Swing your arm down as you kick", action: "Swing your arm"),
        .muayThaiTeepNoKneeChamber: .init(
            fault: "Knee stays low", cue: "Lift your knee before you push", action: "Knee up first"),
        .muayThaiTeepFallingForward: .init(
            fault: "Falling into the teep", cue: "Lean back a little as you push", action: "Stay balanced"),
        .muayThaiStraightKneeTravelVertical: .init(
            fault: "Knee goes up, not forward", cue: "Drive your knee through the target", action: "Drive your knee forward"),
        .muayThaiStraightKneeNoHipThrust: .init(
            fault: "Hips stay back", cue: "Push your hips into the knee", action: "Push your hips in"),
        .muayThaiHorizontalElbowTooWide: .init(
            fault: "Elbow swings wide", cue: "Keep the elbow close and tight", action: "Tighten your elbow"),
        .muayThaiHorizontalElbowNoBodyRotation: .init(
            fault: "Body stays square", cue: "Turn your body with the elbow", action: "Turn your body"),
        .muayThaiMovementCrossingFeet: .init(
            fault: "Feet cross", cue: "Step without crossing your feet", action: "Keep your stance"),
        .muayThaiMovementFlatFooted: .init(
            fault: "Flat on your feet", cue: "Stay light on the balls of your feet", action: "Stay light"),
        .muayThaiCaptureQualityLimited: .init(
            fault: "Hard to see from here", cue: "Film with your whole body in frame", action: "Move the camera"),
        .muayThaiAnalysisCoverageLimited: .init(
            fault: "Couldn't check everything", cue: "No faults found, but some checks can't be done from video yet", action: "Film the next one"),
    ]
}

/// The words for a check that found no fault, and for one that could not be made.
enum CheckLines {
    /// "Stayed over your base"
    static func passed(_ kind: MovementIssueKind) -> String? { words[kind]?.passed }
    /// "Lean". Names the check, never the fault.
    static func topic(_ kind: MovementIssueKind) -> String? { words[kind]?.topic }

    private static let words: [MovementIssueKind: (passed: String, topic: String)] = [
        .squatDepthTooShallow: ("Hips passed your knees", "Depth"),
        .squatIncompleteROM: ("Stood all the way up", "Standing all the way up"),
        .squatKneeValgus: ("Knees stayed out", "Knees caving in"),
        .squatForwardLean: ("Chest stayed up", "Forward lean"),

        .runningLowCadence: ("Quick steps", "Step rate"),
        .runningExcessiveForwardLean: ("Ran tall", "Forward lean"),
        .runningExcessiveVerticalOscillation: ("Little bounce", "Bounce"),
        .runningAsymmetricStride: ("Even stride", "Left and right stride"),
        .runningOverstriding: ("Feet landed under your hips", "Where your feet land"),

        .muayThaiJabRearHandDropping: ("Rear hand stayed up on the jab", "Rear hand during the jab"),
        .muayThaiJabPoorRetraction: ("Jab came back fast", "Jab coming back"),
        .muayThaiPostureForwardOverBase: ("Stayed over your base", "Leaning over your front foot"),
        .muayThaiCrossNoHipRotation: ("Hips turned with the cross", "Hip turn on the cross"),
        .muayThaiCrossRearHeelNotPivoting: ("Back foot turned", "Back foot pivot"),
        .muayThaiLeadHookArmOnly: ("Body turned with the hook", "Body turn on the hook"),
        .muayThaiLeadHookTooWide: ("Hook stayed tight", "Width of the hook"),
        .muayThaiRoundhouseNoSupportFootPivot: ("Standing foot turned", "Standing foot pivot"),
        .muayThaiRoundhouseNoHipTurnover: ("Hip rolled over", "Hip turn on the kick"),
        .muayThaiRoundhouseKickingWithFoot: ("Landed with the shin", "Shin or foot contact"),
        .muayThaiRoundhouseNoArmCounterbalance: ("Arm swung with the kick", "Arm swing on the kick"),
        .muayThaiTeepNoKneeChamber: ("Knee came up first", "Knee lift before the teep"),
        .muayThaiTeepFallingForward: ("Stayed balanced", "Balance on the teep"),
        .muayThaiStraightKneeTravelVertical: ("Knee drove forward", "Direction of the knee"),
        .muayThaiStraightKneeNoHipThrust: ("Hips pushed in", "Hip drive on the knee"),
        .muayThaiHorizontalElbowTooWide: ("Elbow stayed tight", "Width of the elbow"),
        .muayThaiHorizontalElbowNoBodyRotation: ("Body turned with the elbow", "Body turn on the elbow"),
        .muayThaiMovementCrossingFeet: ("Feet didn't cross", "Feet crossing"),
        .muayThaiMovementFlatFooted: ("Light on your feet", "Weight on the balls of your feet"),
    ]
}

extension MovementIssueKind {
    /// About the recording, not about the athlete.
    var isAboutTheClip: Bool {
        [.squatCameraAngleLimited, .squatCaptureQualityLimited, .muayThaiCaptureQualityLimited,
         .muayThaiAnalysisCoverageLimited, .runningCaptureQualityLimited].contains(self)
    }
}

extension MovementType {
    /// Movements the app can review today, in the order they are shown.
    static let reviewable: [MovementType] = [.squat, .muayThai, .running]

    /// "Record squat", "Record a run"
    var recordTitle: String {
        switch self {
        case .running: return "Record a run"
        case .muayThai: return "Record Muay Thai"
        default: return "Record \(displayName.lowercased())"
        }
    }

    /// "From your last set"
    var effortName: String {
        switch self {
        case .running: return "run"
        case .muayThai: return "round"
        default: return "set"
        }
    }
}
