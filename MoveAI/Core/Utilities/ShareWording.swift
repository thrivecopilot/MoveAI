import Foundation

/// Count and coverage wording for Review Details, the score card and the exported clip.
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
        guard let score = result.reliableScore, hasJudgedCoverage(in: result) else { return nil }
        return grade(score)
    }

    private static func hasJudgedCoverage(in result: AnalysisResult) -> Bool {
        guard let checks = result.checks else { return false }
        let judged = Set(checks.passed).union(FormFault.all(in: result).compactMap(\.kind))
        let skipped = Set(checks.notJudged).subtracting(judged)
        return !judged.isEmpty && judged.count >= skipped.count
    }

    private static func grade(_ score: Double) -> String {
        if score >= 85 { return "ELITE FORM" }
        if score >= 75 { return "SOLID FORM" }
        if score >= 60 { return "BUILDING" }
        return "FOCUS AREA"
    }

    struct UnitCount {
        let total: Int
        let unitLabel: String
        let clean: Int?
        let text: String
    }

    /// Share the measured total even when there is too little evidence to call any unit clean.
    static func count(in result: AnalysisResult) -> UnitCount? {
        guard result.reliableScore != nil, let summary = AnalysisSummaryBuilder.buildLegacy(from: result),
              summary.totalUnits > 0 else { return nil }
        let total = summary.totalUnits
        let unitLabel: String
        switch summary.unitKind {
        case .rep: unitLabel = total == 1 ? "REP" : "REPS"
        case .strike: unitLabel = total == 1 ? "STRIKE" : "STRIKES"
        case .attempt: unitLabel = total == 1 ? "SEGMENT" : "SEGMENTS"
        }
        let clean: Int? = hasJudgedCoverage(in: result) ? summary.goodUnits : nil
        let text: String
        if let clean, summary.unitKind != .strike {
            text = "\(clean)/\(total) " + (summary.unitKind == .rep ? "GOOD" : "CLEAN")
        } else {
            text = "\(total) \(unitLabel)"
        }
        return UnitCount(total: total, unitLabel: unitLabel, clean: clean, text: text)
    }

    /// The sentence in Review Details. Strike summaries already disclose unjudged strikes.
    static func reviewCountText(in result: AnalysisResult) -> String? {
        guard result.reliableScore != nil, let summary = AnalysisSummaryBuilder.buildLegacy(from: result), summary.totalUnits > 0 else { return nil }
        switch summary.unitKind {
        case .rep:
            let reps = summary.totalUnits == 1 ? "rep" : "reps"
            let total = "\(summary.totalUnits) \(reps)"
            guard hasJudgedCoverage(in: result) else { return total }
            return "\(summary.goodUnits) of \(total) looked good"
        case .strike:
            let good = "\(summary.goodUnits) of \(summary.totalUnits) strikes looked good"
            guard let unchecked = summary.uncheckedUnits, unchecked > 0 else { return good }
            return good + ". \(unchecked) not fully checked."
        case .attempt: return nil
        }
    }

    /// A scored highlight with neither a count nor a supported grade keeps a neutral label.
    static func highlightSummary(in result: AnalysisResult) -> String {
        count(in: result)?.text ?? scoreCardGrade(in: result) ?? "FORM CLIP"
    }
}
