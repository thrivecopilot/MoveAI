import Foundation

/// One thing to fix in a clip, with every moment it happened.
struct FormFault: Identifiable {
    let id: String
    let kind: MovementIssueKind?
    let lines: CoachLines
    let severity: FeedbackSeverity
    /// In time order. Never empty.
    let moments: [FormFeedback]
    /// The clearest example, the one to show first.
    let worst: FormFeedback

    var repNumbers: Set<Int> { Set(moments.compactMap(\.repNumber)) }

    /// The faults in a clip, the most important first.
    static func all(in result: AnalysisResult) -> [FormFault] {
        // Partial measurements are not reliable coaching when capture failed.
        guard result.reliableScore != nil else { return [] }
        let warnings = result.feedback.filter { item in
            guard item.severity == .warning || item.severity == .critical else { return false }
            return !(MovementIssueResolver.resolve(for: item)?.isAboutTheClip ?? false)
        }
        let groups = Dictionary(grouping: warnings) { item in
            MovementIssueResolver.resolve(for: item)?.rawValue ?? "message.\(item.message)"
        }
        return groups.compactMap { id, items -> FormFault? in
            let moments = items.sorted { $0.timestamp < $1.timestamp }
            guard let worst = moments.first(where: { $0.severity == .critical }) ?? moments.first else { return nil }
            let kind = MovementIssueResolver.resolve(for: worst)
            return FormFault(
                id: id,
                kind: kind,
                lines: kind.flatMap(CoachLines.lines(for:))
                    ?? CoachLines(fault: worst.message, cue: "", action: worst.message),
                severity: worst.severity,
                moments: moments,
                worst: worst
            )
        }
        .sorted { a, b in
            if a.severity != b.severity { return a.severity == .critical }
            if a.moments.count != b.moments.count { return a.moments.count > b.moments.count }
            if a.worst.timestamp != b.worst.timestamp { return a.worst.timestamp < b.worst.timestamp }
            return a.id < b.id
        }
    }

    static func leanCoverageNote(_ checks: FormChecks?) -> String? {
        guard let coverage = checks?.leanCoverage, coverage.total > coverage.judged else { return nil }
        return "Lean couldn't be judged in \(coverage.total - coverage.judged) of \(coverage.total) \(coverage.total == 1 ? "rep" : "reps")."
    }

    /// What to say when a clip has no faults: which checks passed, and how many could not be
    /// judged. Nil when a problem with the clip matters more, and for sessions saved before
    /// checks were recorded.
    static func checksSummary(in result: AnalysisResult) -> (headline: String, detail: String, skipped: String?)? {
        guard result.reliableScore != nil, all(in: result).isEmpty, let checks = result.checks,
              !result.feedback.contains(where: { $0.issueKind == .squatCameraAngleLimited }) else { return nil }
        let passed = checks.passed.compactMap(CheckLines.passed)
        let skipped = checks.notJudged.compactMap(CheckLines.topic).count
        let skippedCount = skipped == 0 ? nil : "\(skipped) \(skipped == 1 ? "check" : "checks") couldn't be judged."
        let notes = [skippedCount, leanCoverageNote(checks)].compactMap { $0 }
        let skippedText = notes.isEmpty ? nil : notes.joined(separator: " ")
        guard !passed.isEmpty else {
            guard let skippedText, clipProblem(in: result) == nil else { return nil }
            return ("No faults seen", skippedText, skippedText)
        }
        let detail = [passed.joined(separator: ". ") + ".", skippedText].compactMap { $0 }.joined(separator: " ")
        return ("\(passed.count) \(passed.count == 1 ? "check" : "checks") passed", detail, skippedText)
    }

    /// Compact words for History: keep the fault or filming advice, but never call an
    /// unjudged check a pass. Train uses the same checksSummary for its last clip card.
    static func historyCardMessage(in result: AnalysisResult?) -> (headline: String, skipped: String?) {
        guard let result else { return ("Not reviewed yet", nil) }
        if let fault = all(in: result).first { return (fault.lines.fault, nil) }
        if let checks = checksSummary(in: result) { return (checks.headline, checks.skipped) }
        return (clipProblem(in: result)?.fault ?? "Looked good", nil)
    }

    static func wasTooFarAway(_ result: AnalysisResult) -> Bool {
        result.feedback.contains {
            $0.issueKind == .muayThaiCaptureQualityLimited && $0.severity == .critical
                && $0.message.contains(MuayThaiAnalyzer.tooFarAwayReason)
        }
    }

    /// Why a clip could not be read properly, if the analyzer said so.
    static func clipProblem(in result: AnalysisResult) -> CoachLines? {
        if result.reliableScore == nil {
            if wasTooFarAway(result) {
                return CoachLines(fault: "Too far away", cue: "No score. Move closer and film again.", action: "Move closer")
            }
            return CoachLines(
                fault: "Not enough visible",
                cue: "No score. Film again in good light with your whole body in frame.",
                action: "Film again"
            )
        }
        return result.feedback
            .compactMap { MovementIssueResolver.resolve(for: $0) }
            .first(where: \.isAboutTheClip)
            .flatMap(CoachLines.lines(for:))
    }
}

/// What to mark on the body while a fault is on screen.
struct FaultMark: Equatable {
    var joints: Set<BodyJoint> = []
    /// Draws a dotted line across the picture at the height of this joint.
    var level: BodyJoint?

    init(joints: Set<BodyJoint> = [], level: BodyJoint? = nil) {
        self.joints = joints
        self.level = level
    }

    /// - Parameter nearSide: The side facing the camera, or nil when both sides are visible.
    init(moment: FormFeedback, nearSide: BodySide?) {
        let kind = MovementIssueResolver.resolve(for: moment)
        switch kind {
        case .squatDepthTooShallow?, .squatIncompleteROM?, .squatDepthInconsistent?:
            let side = nearSide ?? .left
            joints = nearSide == nil ? [.leftHip, .rightHip] : [side.joint(left: .leftHip, right: .rightHip)]
            level = side.joint(left: .leftKnee, right: .rightKnee)
        default:
            let affected = moment.affectedBodyJoints
                ?? kind.flatMap { SquatCueLibrary.entry(for: $0)?.overlayTargets.joints }
                ?? []
            let near = affected.filter { joint in
                switch nearSide {
                case .left?: return !joint.isRightSide
                case .right?: return !joint.isLeftSide
                case nil: return true
                }
            }
            joints = Set(near.isEmpty ? affected : near)
        }
    }
}

enum BodySide {
    case left, right

    func joint(left: BodyJoint, right: BodyJoint) -> BodyJoint {
        self == .left ? left : right
    }
}
