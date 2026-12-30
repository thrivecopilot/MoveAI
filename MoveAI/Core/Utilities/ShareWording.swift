import Foundation

/// The short words on everything that is shared: the score card and the exported clip.
enum ShareWording {
    enum ScoreCardTakeaway {
        case faults([FormFault])
        case limited(headline: String, detail: String)
        case clean
    }

    /// Share only what the clip actually establishes. Use the same coverage
    /// wording as Review and History rather than turning missing checks into passes.
    static func scoreCardTakeaway(in result: AnalysisResult) -> ScoreCardTakeaway {
        let faults = Array(FormFault.all(in: result).prefix(2))
        if !faults.isEmpty { return .faults(faults) }
        let summary = FormFault.checksSummary(in: result)
        if let summary, let skipped = summary.skipped {
            return .limited(headline: summary.headline, detail: skipped)
        }
        if let problem = FormFault.clipProblem(in: result) {
            return .limited(headline: problem.fault, detail: problem.cue)
        }
        // An old result may not include any check list. A clean score alone is
        // not evidence that every check was evaluated.
        guard summary != nil else {
            return .limited(headline: "No faults seen", detail: "Check coverage not recorded.")
        }
        return .clean
    }

    /// A score can be reliable for what was measured without supporting an overall grade.
    static func scoreCardGrade(in result: AnalysisResult) -> String? {
        guard let score = result.reliableScore, let checks = result.checks else { return nil }
        let judged = Set(checks.passed).union(FormFault.all(in: result).compactMap(\.kind))
        let skipped = Set(checks.notJudged).subtracting(judged)
        guard !judged.isEmpty, judged.count >= skipped.count else { return nil }
        return grade(score)
    }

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
