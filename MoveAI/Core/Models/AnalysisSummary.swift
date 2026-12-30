import Foundation

enum AnalysisUnitKind: String, Codable {
    case rep
    case strike
    case attempt

    var summaryTitle: String {
        switch self {
        case .rep:
            return "Rep Summary"
        case .strike:
            return "Strike Summary"
        case .attempt:
            return "Attempt Summary"
        }
    }
}

/// Which form checks a clip passed, and which could not be judged. A fault is in neither list.
struct FormChecks: Codable, Equatable {
    var passed: [MovementIssueKind] = []
    var notJudged: [MovementIssueKind] = []
    /// Side-view squats only. Older sessions have no per-rep lean coverage.
    var leanCoverage: RepCoverage?

    struct RepCoverage: Codable, Equatable {
        let judged: Int
        let total: Int
    }
}

struct AnalysisSummary: Codable {
    let unitKind: AnalysisUnitKind
    let totalUnits: Int
    let goodUnits: Int
    let unitsNeedingAttention: Int
    let warningEvents: Int
    /// Units with no fault found, but where some checks could not run. Nil in older sessions.
    let uncheckedUnits: Int?

    /// The units that a share of good units may be based on.
    var checkedUnits: Int { max(0, totalUnits - (uncheckedUnits ?? 0)) }

    init(
        unitKind: AnalysisUnitKind,
        totalUnits: Int,
        goodUnits: Int,
        unitsNeedingAttention: Int,
        warningEvents: Int,
        uncheckedUnits: Int? = nil
    ) {
        self.unitKind = unitKind
        self.totalUnits = max(0, totalUnits)
        self.goodUnits = max(0, goodUnits)
        self.unitsNeedingAttention = max(0, unitsNeedingAttention)
        self.warningEvents = max(0, warningEvents)
        self.uncheckedUnits = uncheckedUnits.map { max(0, $0) }
    }
}
