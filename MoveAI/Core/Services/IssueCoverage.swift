import Foundation

/// What a clip allowed the analyzer to judge. Mirrors the view gating in
/// `SquatAnalyzer.generateFeedback` and the checks skipped in `MuayThaiIssueDetectors`: an issue missing from a clip that could not show it
/// is unknown, not fixed.
enum IssueCoverage {
    /// Whether the score includes squat depth. Readable non-squat clips have no depth requirement.
    /// Sessions saved before `cameraAngle` existed are assumed to be judged.
    static func judgesDepth(_ result: AnalysisResult, movement: MovementType) -> Bool {
        guard movement == .squat else { return result.reliableScore != nil }
        return canObserve(.squatDepthTooShallow, in: result, movement: movement)
    }

    /// Two runs are comparable only when both scores included the same known gait checks.
    /// A warning is evidence of a measured check, just as a pass is.
    static func scoresAreComparable(_ lhs: Session, _ rhs: Session) -> Bool {
        guard lhs.movementType == rhs.movementType,
              let left = lhs.analysisResult, let right = rhs.analysisResult,
              left.reliableScore != nil, right.reliableScore != nil else { return false }
        if lhs.movementType == .running {
            guard let basis = runningScoreBasis(left) else { return false }
            return basis == runningScoreBasis(right)
        }
        return judgesDepth(left, movement: lhs.movementType) == judgesDepth(right, movement: rhs.movementType)
    }

    private static func runningScoreBasis(_ result: AnalysisResult) -> Set<MovementIssueKind>? {
        guard let checks = result.checks else { return nil }
        let gait = Set(MovementIssueKind.runningGaitChecks)
        let faults = result.feedback.filter { $0.severity == .warning || $0.severity == .critical }
            .compactMap { MovementIssueResolver.resolve(for: $0) }
        let judged = Set(checks.passed).union(faults).intersection(gait)
        let skipped = Set(checks.notJudged).intersection(gait)
        // Missing or contradictory legacy metadata cannot establish a comparison.
        guard !judged.isEmpty, judged.isDisjoint(with: skipped), judged.union(skipped) == gait else { return nil }
        return judged
    }

    static func canObserve(
        _ kind: MovementIssueKind,
        in result: AnalysisResult,
        movement: MovementType
    ) -> Bool {
        guard result.reliableScore != nil else { return false }
        // Running clips saved before check lists existed say nothing about a missing fault.
        let needsRecordedPass = movement == .muayThai
            || (movement == .running && MovementIssueKind.runningGaitChecks.contains(kind))
        if needsRecordedPass, result.feedback.contains(where: {
            MovementIssueResolver.resolve(for: $0) == kind
                && ($0.severity == .warning || $0.severity == .critical)
        }) {
            // A fault actually seen counts, even if another strike could not be judged.
            return true
        }
        if result.checks?.notJudged.contains(kind) == true { return false }
        if [.muayThaiJabRearHandDropping, .muayThaiJabPoorRetraction].contains(kind),
           (result.analysisSummary?.uncheckedUnits ?? 0) > 0 {
            // These two are skipped on a jab that runs straight into a cross.
            return false
        }
        if needsRecordedPass {
            // Only checks that were measured in this clip appear in the detector's
            // pass list. A missing kind (including legacy results without checks) is
            // unknown, not a pass; for strikes, neither a selected technique nor a mixed clip proves it.
            return result.checks?.passed.contains(kind) == true
        }
        guard movement == .squat else { return true }
        if result.feedback.contains(where: { $0.issueKind == .squatCameraAngleLimited }) {
            return false
        }
        guard let angle = result.cameraAngle else { return true }

        switch kind {
        case .squatDepthTooShallow, .squatIncompleteROM, .squatDepthInconsistent:
            return angle == .side || angle == .diagonal
        case .squatForwardLean, .squatBraceLeak, .squatHeelsLift, .squatButtWink, .squatKneesStayedBack:
            return angle == .side
        case .squatKneeValgus, .squatHipShift:
            return angle == .front || angle == .diagonal
        case .squatFootCollapse:
            return angle == .front
        default:
            return true
        }
    }

    /// The sessions, in the same order, whose view could show this issue. A session that
    /// reported the issue always counts.
    static func observableSessions(for kind: MovementIssueKind, in sessions: [Session]) -> [Session] {
        sessions.filter { session in
            guard let result = session.analysisResult, result.reliableScore != nil else { return false }
            return canObserve(kind, in: result, movement: session.movementType)
                || burden(of: kind, in: session) > 0
        }
    }

    /// Severity-weighted count of an issue in one session (warning 1, critical 2).
    static func burden(of kind: MovementIssueKind, in session: Session) -> Double {
        (session.analysisResult?.feedback ?? []).reduce(0) { total, item in
            guard MovementIssueResolver.resolve(for: item) == kind else { return total }
            switch item.severity {
            case .critical: return total + 2
            case .warning: return total + 1
            case .good, .excellent: return total
            }
        }
    }
}
