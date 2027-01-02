import Foundation

/// What changed for one movement: first clip against latest clip, and each fault's status.
struct ProgressStory {
    struct FaultRow: Identifiable, Equatable {
        enum Status: Equatable {
            case active
            /// Consecutive assessed clips with no observed fault, newest checked clip first.
            case fixed(cleanSessions: Int)
        }

        let kind: MovementIssueKind
        let lines: CoachLines
        let status: Status
        /// "2 of 3 reps"
        let count: String

        var id: String { kind.rawValue }
        var isActive: Bool { status == .active }

        var detail: String {
            switch status {
            case .active: return lines.cue
            case .fixed(cleanSessions: 1): return "Not seen in last checked clip"
            case .fixed(cleanSessions: let sessions): return "Not seen in last \(sessions) checked clips"
            }
        }
    }

    /// The oldest clip that can be compared with the latest one. Nil when there is only one.
    let first: Session?
    let latest: Session?
    /// Scores that can be compared with each other, oldest first.
    let scores: [Double]
    let faults: [FaultRow]
    let lacksComparableEarlierRun: Bool

    /// Only shown when there are recent scored clips but no fault rows.
    let emptyFaultsMessage: String?

    /// Score change from the first clip to the latest.
    var change: Int? {
        guard let from = first?.score, let to = latest?.score else { return nil }
        return Int(to.rounded()) - Int(from.rounded())
    }

    func headline(calendar: Calendar = .current) -> String {
        guard latest != nil else { return "Nothing to compare yet" }
        if lacksComparableEarlierRun { return "No comparable run yet" }
        guard let first, let change else { return "First clip is in" }
        let since = calendar.isDateInToday(first.timestamp)
            ? "today"
            : first.timestamp.formatted(.dateTime.month(.abbreviated).day())
        // Two points either way is noise between clips, not progress.
        switch change {
        case 3...: return "Up \(change) since \(since)"
        case ...(-3): return "Down \(-change) since \(since)"
        default: return "Steady since \(since)"
        }
    }

    /// - Parameter lookback: How many of the newest clips are searched for faults.
    static func build(sessions: [Session], movement: MovementType, lookback: Int = 10) -> ProgressStory {
        let analyzed = sessions
            .filter { $0.movementType == movement && $0.score != nil }
            .sorted { $0.timestamp > $1.timestamp }
        let latest = analyzed.first

        // Keep the latest clip visible even when its older check metadata is unknown.
        let comparable = analyzed.filter { clip in
            guard let latest else { return false }
            return clip.id == latest.id || IssueCoverage.scoresAreComparable(clip, latest)
        }

        let recent = Array(analyzed.prefix(lookback))
        let rows = faultRows(in: recent)
        let emptyMessage: String?
        if !rows.isEmpty || recent.isEmpty {
            emptyMessage = nil
        } else {
            let allAssessed = recent.allSatisfy { session in
                guard let result = session.analysisResult,
                      case .clean = ShareWording.scoreCardTakeaway(in: result) else { return false }
                return true
            }
            emptyMessage = allAssessed
                ? "No faults found in the recorded checks."
                : "No tracked faults to show. Not every check was confirmed."
        }

        return ProgressStory(
            first: comparable.count > 1 ? comparable.last : nil,
            latest: latest,
            scores: comparable.reversed().compactMap(\.score),
            faults: rows,
            lacksComparableEarlierRun: movement == .running && analyzed.count > 1 && comparable.count == 1,
            emptyFaultsMessage: emptyMessage
        )
    }

    private static func faultRows(in recent: [Session]) -> [FaultRow] {
        // Newest first, so a fault from the latest clip comes before an older one.
        var kinds: [MovementIssueKind] = []
        for session in recent {
            for fault in session.analysisResult.map({ FormFault.all(in: $0) }) ?? [] {
                if let kind = fault.kind, !kinds.contains(kind) { kinds.append(kind) }
            }
        }

        let rows = kinds.compactMap { kind -> FaultRow? in
            guard let lines = CoachLines.lines(for: kind) else { return nil }
            // A clip from the wrong angle says nothing about this fault.
            let observed = IssueCoverage.observableSessions(for: kind, in: recent)
            guard let newest = observed.first else { return nil }
            let clean = observed.prefix { IssueCoverage.burden(of: kind, in: $0) == 0 }.count
            return FaultRow(
                kind: kind,
                lines: lines,
                status: clean == 0 ? .active : .fixed(cleanSessions: clean),
                count: countText(for: kind, in: newest)
            )
        }
        return Array(rows.filter(\.isActive).prefix(3)) + Array(rows.filter { !$0.isActive }.prefix(2))
    }

    private static func countText(for kind: MovementIssueKind, in session: Session) -> String {
        guard let result = session.analysisResult else { return "" }
        let fault = FormFault.all(in: result).first { $0.kind == kind }
        let summary = AnalysisSummaryBuilder.buildLegacy(from: result)

        if summary?.unitKind == .rep, let total = summary?.totalUnits, total > 0 {
            // A fault without a rep number is about the whole set.
            let reps = fault?.repNumbers.count ?? 0
            if fault == nil || reps > 0 {
                return "\(min(reps, total)) of \(total) \(total == 1 ? "rep" : "reps")"
            }
            return "Whole set"
        }
        switch fault?.moments.count ?? 0 {
        case 0: return "Not seen"
        case 1: return "Once"
        case let times: return "\(times) times"
        }
    }
}
