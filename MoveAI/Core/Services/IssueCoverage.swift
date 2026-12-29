import Foundation

/// What a clip allowed the analyzer to judge. Mirrors the view gating in
/// `SquatAnalyzer.generateFeedback` and the checks skipped in `MuayThaiIssueDetectors`: an issue missing from a clip that could not show it
/// is unknown, not fixed.
enum IssueCoverage {
    /// Whether the score includes squat depth. Always true for other movements.
    /// Sessions saved before `cameraAngle` existed are assumed to be judged.
    static func judgesDepth(_ result: AnalysisResult, movement: MovementType) -> Bool {
        canObserve(.squatDepthTooShallow, in: result, movement: movement)
    }

    static func canObserve(
        _ kind: MovementIssueKind,
        in result: AnalysisResult,
        movement: MovementType
    ) -> Bool {
        guard result.reliableScore != nil else { return false }
        if result.checks?.notJudged.contains(kind) == true { return false }
        if [.muayThaiJabRearHandDropping, .muayThaiJabPoorRetraction].contains(kind),
           (result.analysisSummary?.uncheckedUnits ?? 0) > 0 {
            // These two are skipped on a jab that runs straight into a cross.
            return false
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
