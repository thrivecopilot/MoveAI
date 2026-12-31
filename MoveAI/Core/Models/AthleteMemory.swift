import Foundation

/// Personal movement baseline computed deterministically from persisted analyzed session history.
struct MovementBaseline: Equatable {
    let movement: MovementType
    let personalBestScore: Double
    let personalBestSessionId: UUID
    let personalBestDate: Date
    /// False when no clip so far was filmed from an angle that shows squat depth.
    let personalBestJudgedDepth: Bool
    let averageScore: Double
    let totalAnalyzedSessions: Int
    let dominantCameraAngle: CameraAngle?
    let dominantFightStance: FightStance?
    let personalGoodUnitRate: Double?

    var personalBestInt: Int {
        Int(personalBestScore.rounded())
    }

    var averageScoreInt: Int {
        Int(averageScore.rounded())
    }

    var goodUnitRatePercent: Int? {
        personalGoodUnitRate.map { Int(($0 * 100).rounded()) }
    }
}

/// Compares a target session against the athlete's best comparable score strictly before that session.
struct SessionComparisonInsight: Equatable {
    let targetSessionId: UUID
    let targetScore: Double
    let referenceBestSessionId: UUID
    let referenceBestScore: Double
    let referenceBestDate: Date
    let isNewPersonalBest: Bool
    let isMatchedPersonalBest: Bool
    let scoreDelta: Double
    let goodUnitRateDelta: Double?
    let resolvedIssues: [MovementIssueKind]
    let resolvedIssueTitles: [String]
    let headline: String
    let detail: String

    var badgeLabel: String {
        if isNewPersonalBest { return "NEW PR" }
        if isMatchedPersonalBest { return "TIED PR" }
        return "VS BEST"
    }

    var formattedScoreDelta: String {
        if abs(scoreDelta) < 0.05 {
            return "0"
        }
        let rounded = scoreDelta.rounded()
        if abs(scoreDelta - rounded) < 0.05 {
            let intDelta = Int(rounded)
            return intDelta > 0 ? "+\(intDelta)" : "\(intDelta)"
        }
        return String(format: "%+.1f", scoreDelta)
    }

    var formattedGoodUnitRateDelta: String? {
        guard let goodUnitRateDelta else { return nil }
        let percent = Int((goodUnitRateDelta * 100).rounded())
        if percent > 0 {
            return "+\(percent)%"
        }
        return "\(percent)%"
    }
}

/// Closed-loop coaching memory status for the top recurring issue.
enum CueEffectivenessStatus: String, Equatable, Codable {
    case working
    case plateaued
    case calibrating

    var pillTitle: String {
        switch self {
        case .working:
            return "CUE WORKING"
        case .plateaued:
            return "ADAPT CUE"
        case .calibrating:
            return "CALIBRATING"
        }
    }

    var displayTitle: String {
        switch self {
        case .working:
            return "Cue Working"
        case .plateaued:
            return "Try Alternate Cue"
        case .calibrating:
            return "Building Baseline"
        }
    }
}

/// Evaluates whether the athlete's active coaching cue is reducing issue burden or should adapt.
struct CueEffectivenessInsight: Equatable {
    let status: CueEffectivenessStatus
    let issueKind: MovementIssueKind?
    let issueTitle: String?
    let primaryCue: String?
    let alternateCue: String?
    /// Negative values indicate burden dropped (e.g. -50.0 means 50% drop).
    let burdenChangePercent: Double?
    /// Positive percentage drop when `status == .working` and burden decreased (e.g. 50 for 50% drop).
    let burdenDropPercent: Int?
    let sessionsEvaluated: Int
    let sessionsNeededForBaseline: Int
    let headline: String
    let detail: String
}

/// Compounding Athlete Memory snapshot for a single movement discipline.
struct AthleteMemorySnapshot: Equatable {
    let movement: MovementType
    let baseline: MovementBaseline
    let bestVsLatest: SessionComparisonInsight?
    /// False when the latest clip's camera angle could not show squat depth, so it is not compared.
    let latestJudgedDepth: Bool
    let cueEffectiveness: CueEffectivenessInsight
}
