import Foundation

/// The short words on everything that is shared: the score card and the exported clip.
enum ShareWording {
    static func grade(_ score: Double) -> String {
        if score >= 85 { return "ELITE FORM" }
        if score >= 75 { return "SOLID FORM" }
        if score >= 60 { return "BUILDING" }
        return "FOCUS AREA"
    }

    /// "3/4 GOOD", or nil when nothing was counted.
    static func count(_ summary: AnalysisSummary?) -> String? {
        guard let summary, summary.totalUnits > 0 else { return nil }
        switch summary.unitKind {
        case .rep: return "\(summary.goodUnits)/\(summary.totalUnits) GOOD"
        case .strike: return "\(summary.totalUnits) \(summary.totalUnits == 1 ? "STRIKE" : "STRIKES")"
        case .attempt: return "\(summary.goodUnits)/\(summary.totalUnits) CLEAN"
        }
    }
}
