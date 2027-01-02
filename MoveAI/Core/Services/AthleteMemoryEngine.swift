import Foundation

/// Pure deterministic engine that derives compounding athlete memory from persisted `[Session]` history.
enum AthleteMemoryEngine {
    private static let warningWeight = 1.0
    private static let criticalWeight = 2.0
    private static let lookbackRecencyWeights: [Double] = [1.00, 0.85, 0.70, 0.55, 0.40]
    private static let workingDropThreshold = -0.25
    private static let minimumSessionsForBaseline = 3

    private static let nonActionableCaptureIssueKinds: Set<MovementIssueKind> = [
        .squatCameraAngleLimited,
        .squatCaptureQualityLimited,
        .muayThaiCaptureQualityLimited,
        .muayThaiAnalysisCoverageLimited,
        .runningCaptureQualityLimited,
    ]

    private struct IssueAccumulator {
        let kind: MovementIssueKind
        var weightedBurden: Double = 0
        var sessionsSeen: Set<UUID> = []
        var newestWindowBurden: Double = 0
        var priorWindowBurden: Double = 0
        var newestWindowCount: Int = 0
        var priorWindowCount: Int = 0
    }

    // MARK: - Snapshot

    static func buildSnapshot(
        sessions: [Session],
        movement: MovementType,
        lookback: Int = 5
    ) -> AthleteMemorySnapshot? {
        let analyzed = analyzedSessions(from: sessions, movement: movement)
        guard let baseline = buildBaseline(fromAnalyzedSorted: analyzed, movement: movement) else {
            return nil
        }

        let bestVsLatest = analyzed.first.flatMap { latest in
            compareSession(latest, against: analyzed)
        }
        let cueEffectiveness = evaluateCueEffectiveness(
            fromAnalyzedSorted: analyzed,
            movement: movement,
            lookback: lookback
        )

        return AthleteMemorySnapshot(
            movement: movement,
            baseline: baseline,
            bestVsLatest: bestVsLatest,
            latestJudgedDepth: analyzed.first.map(judgesDepth) ?? true,
            cueEffectiveness: cueEffectiveness
        )
    }

    // MARK: - Movement Baseline

    static func buildBaseline(
        from sessions: [Session],
        movement: MovementType
    ) -> MovementBaseline? {
        let analyzed = analyzedSessions(from: sessions, movement: movement)
        return buildBaseline(fromAnalyzedSorted: analyzed, movement: movement)
    }

    private static func buildBaseline(
        fromAnalyzedSorted analyzed: [Session],
        movement: MovementType
    ) -> MovementBaseline? {
        guard !analyzed.isEmpty else { return nil }

        // A front view skips depth, so its score is not comparable to one that includes it.
        let depthJudged = analyzed.filter(judgesDepth)
        guard let bestSession = bestScoredSession(in: depthJudged.isEmpty ? analyzed : depthJudged),
              let bestScore = bestSession.score else {
            return nil
        }

        let scores = analyzed.compactMap { $0.score }
        let averageScore = scores.reduce(0, +) / Double(max(scores.count, 1))

        let dominantCameraAngle = dominantValue(
            in: analyzed.compactMap { $0.analysisResult?.cameraAngle }
        )

        let dominantFightStance = dominantValue(
            in: analyzed.compactMap { session -> FightStance? in
                guard let stance = session.fightStance, stance != .unknown else { return nil }
                return stance
            }
        )

        var totalGoodUnits = 0
        var totalUnits = 0
        for session in analyzed {
            guard let result = session.analysisResult,
                  let summary = AnalysisSummaryBuilder.buildLegacy(from: result),
                  summary.checkedUnits > 0 else {
                continue
            }
            totalGoodUnits += summary.goodUnits
            totalUnits += summary.checkedUnits
        }
        let personalGoodUnitRate: Double? = totalUnits > 0
            ? Double(totalGoodUnits) / Double(totalUnits)
            : nil

        return MovementBaseline(
            movement: movement,
            personalBestScore: bestScore,
            personalBestSessionId: bestSession.id,
            personalBestDate: bestSession.timestamp,
            personalBestJudgedDepth: !depthJudged.isEmpty,
            averageScore: averageScore,
            totalAnalyzedSessions: analyzed.count,
            dominantCameraAngle: dominantCameraAngle,
            dominantFightStance: dominantFightStance,
            personalGoodUnitRate: personalGoodUnitRate
        )
    }

    // MARK: - Best vs. Latest Comparison

    /// Returns nil when the target's camera angle could not show squat depth: its score
    /// leaves depth out, so it can't be ranked against a personal best.
    static func compareSession(
        _ target: Session,
        against history: [Session]
    ) -> SessionComparisonInsight? {
        guard let targetResult = target.analysisResult, targetResult.reliableScore != nil, judgesDepth(target) else { return nil }

        // A later clip (or one with the exact same timestamp) is not a previous best.
        let priorSessions = analyzedSessions(from: history, movement: target.movementType)
            .filter { $0.id != target.id && $0.timestamp < target.timestamp }

        guard let referenceBest = bestScoredSession(in: priorSessions.filter { IssueCoverage.scoresAreComparable($0, target) }),
              let referenceBestResult = referenceBest.analysisResult else {
            return nil
        }

        let targetScore = targetResult.score
        let referenceBestScore = referenceBestResult.score
        let scoreDelta = targetScore - referenceBestScore
        let isNewPersonalBest = scoreDelta > 0.0001
        let isMatchedPersonalBest = abs(scoreDelta) <= 0.0001

        let goodUnitRateDelta: Double? = {
            guard let targetRate = goodUnitRate(for: targetResult),
                  let referenceRate = goodUnitRate(for: referenceBestResult) else {
                return nil
            }
            return targetRate - referenceRate
        }()

        // Issues seen before this session that did not recur.
        let targetIssues = actionableIssueKinds(in: targetResult)
        var priorIssueCounts: [MovementIssueKind: Int] = [:]
        for session in priorSessions {
            guard let result = session.analysisResult else { continue }
            for kind in actionableIssueKinds(in: result) {
                priorIssueCounts[kind, default: 0] += 1
            }
        }

        let resolvedIssues = priorIssueCounts.keys
            .filter {
                !targetIssues.contains($0)
                    && IssueCoverage.canObserve($0, in: targetResult, movement: target.movementType)
            }
            .sorted { lhs, rhs in
                let lhsCount = priorIssueCounts[lhs] ?? 0
                let rhsCount = priorIssueCounts[rhs] ?? 0
                if lhsCount != rhsCount { return lhsCount > rhsCount }
                return lhs.rawValue < rhs.rawValue
            }

        let resolvedTitles = resolvedIssues.map { issueTitle(for: $0) }

        let headline = comparisonHeadline(
            isNewPersonalBest: isNewPersonalBest,
            isMatchedPersonalBest: isMatchedPersonalBest,
            scoreDelta: scoreDelta
        )

        let detail = comparisonDetail(
            isNewPersonalBest: isNewPersonalBest,
            isMatchedPersonalBest: isMatchedPersonalBest,
            scoreDelta: scoreDelta,
            referenceBestScore: referenceBestScore,
            resolvedTitles: resolvedTitles
        )

        return SessionComparisonInsight(
            targetSessionId: target.id,
            targetScore: targetScore,
            referenceBestSessionId: referenceBest.id,
            referenceBestScore: referenceBestScore,
            referenceBestDate: referenceBest.timestamp,
            isNewPersonalBest: isNewPersonalBest,
            isMatchedPersonalBest: isMatchedPersonalBest,
            scoreDelta: scoreDelta,
            goodUnitRateDelta: goodUnitRateDelta,
            resolvedIssues: resolvedIssues,
            resolvedIssueTitles: resolvedTitles,
            headline: headline,
            detail: detail
        )
    }

    // MARK: - Closed-Loop Cue Effectiveness

    static func evaluateCueEffectiveness(
        from sessions: [Session],
        movement: MovementType,
        lookback: Int = 5
    ) -> CueEffectivenessInsight {
        let analyzed = analyzedSessions(from: sessions, movement: movement)
        return evaluateCueEffectiveness(fromAnalyzedSorted: analyzed, movement: movement, lookback: lookback)
    }

    private static func evaluateCueEffectiveness(
        fromAnalyzedSorted analyzed: [Session],
        movement: MovementType,
        lookback: Int
    ) -> CueEffectivenessInsight {
        let recentLimit = max(lookback, minimumSessionsForBaseline)
        let recent = Array(analyzed.prefix(recentLimit))

        let topIssue = topRecurringIssue(in: recent)

        if analyzed.count < minimumSessionsForBaseline {
            let needed = minimumSessionsForBaseline - analyzed.count
            let clipWord = needed == 1 ? "clip" : "clips"
            let kind = topIssue?.kind
            return CueEffectivenessInsight(
                status: .calibrating,
                issueKind: kind,
                issueTitle: kind.map { issueTitle(for: $0) },
                primaryCue: kind.map { primaryCue(for: $0) },
                alternateCue: nil,
                burdenChangePercent: nil,
                burdenDropPercent: nil,
                sessionsEvaluated: analyzed.count,
                sessionsNeededForBaseline: needed,
                headline: CueEffectivenessStatus.calibrating.displayTitle,
                detail: "Record \(needed) more analyzed \(movement.displayName.lowercased()) \(clipWord) to lock in your personal baseline."
            )
        }

        guard let topIssue else {
            return CueEffectivenessInsight(
                status: .working,
                issueKind: nil,
                issueTitle: nil,
                primaryCue: nil,
                alternateCue: nil,
                burdenChangePercent: nil,
                burdenDropPercent: nil,
                sessionsEvaluated: recent.count,
                sessionsNeededForBaseline: 0,
                headline: CueEffectivenessStatus.working.displayTitle,
                detail: "No recurring form issues detected across your last \(recent.count) \(movement.displayName.lowercased()) clips. Keep reinforcing your current setup."
            )
        }

        let newestCount = topIssue.newestWindowCount
        let priorCount = topIssue.priorWindowCount
        let newestAvg = topIssue.newestWindowBurden / Double(max(newestCount, 1))
        let priorAvg = priorCount > 0 ? (topIssue.priorWindowBurden / Double(priorCount)) : 0

        let title = issueTitle(for: topIssue.kind)
        let primary = primaryCue(for: topIssue.kind)

        if priorAvg > 0 {
            let relativeChange = (newestAvg - priorAvg) / priorAvg
            let changePercent = relativeChange * 100.0

            if relativeChange <= workingDropThreshold {
                let dropInt = Int(min(100, max(25, (-changePercent).rounded())))
                return CueEffectivenessInsight(
                    status: .working,
                    issueKind: topIssue.kind,
                    issueTitle: title,
                    primaryCue: primary,
                    alternateCue: nil,
                    burdenChangePercent: changePercent,
                    burdenDropPercent: dropInt,
                    sessionsEvaluated: recent.count,
                    sessionsNeededForBaseline: 0,
                    headline: CueEffectivenessStatus.working.displayTitle,
                    detail: "\(title) dropped \(dropInt)% across your latest sessions. Keep reinforcing: \"\(primary)\""
                )
            }
        }

        if topIssue.sessionsSeen.count >= minimumSessionsForBaseline {
            let rotationIndex = max(0, topIssue.sessionsSeen.count - minimumSessionsForBaseline)
            let alternate = alternateCue(
                for: topIssue.kind,
                excluding: primary,
                rotationIndex: rotationIndex
            )
            let changePercent: Double? = priorAvg > 0
                ? ((newestAvg - priorAvg) / priorAvg) * 100.0
                : nil

            return CueEffectivenessInsight(
                status: .plateaued,
                issueKind: topIssue.kind,
                issueTitle: title,
                primaryCue: primary,
                alternateCue: alternate,
                burdenChangePercent: changePercent,
                burdenDropPercent: nil,
                sessionsEvaluated: recent.count,
                sessionsNeededForBaseline: 0,
                headline: CueEffectivenessStatus.plateaued.displayTitle,
                detail: "\(title) appeared in \(topIssue.sessionsSeen.count) of your last \(recent.count) sessions without dropping. Switch to a fresh cue."
            )
        }

        let needed = max(1, minimumSessionsForBaseline - topIssue.sessionsSeen.count)
        let sessionWord = needed == 1 ? "session" : "sessions"
        return CueEffectivenessInsight(
            status: .calibrating,
            issueKind: topIssue.kind,
            issueTitle: title,
            primaryCue: primary,
            alternateCue: nil,
            burdenChangePercent: nil,
            burdenDropPercent: nil,
            sessionsEvaluated: recent.count,
            sessionsNeededForBaseline: needed,
            headline: CueEffectivenessStatus.calibrating.displayTitle,
            detail: "Tracking \(title.lowercased()) across recent clips. Record \(needed) more \(sessionWord) to confirm cue response."
        )
    }

    // MARK: - Alternate Cue Selection

    static func alternateCue(
        for kind: MovementIssueKind,
        excluding primaryCue: String? = nil,
        rotationIndex: Int = 0
    ) -> String {
        let normalizedPrimary = primaryCue?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        var rawCandidates: [String] = []
        if let entry = MovementCueCatalog.entry(for: kind) {
            rawCandidates.append(contentsOf: entry.backupCues)
        }
        rawCandidates.append(contentsOf: curatedAlternateCues(for: kind))
        rawCandidates.append(TrendsMappings.targetGoal(for: kind))
        rawCandidates.append("Slow the tempo on warm-up reps and own the exact target position.")

        var seen = Set<String>()
        var distinctCandidates: [String] = []
        for candidate in rawCandidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let normalized = trimmed.lowercased()
            if let normalizedPrimary, normalized == normalizedPrimary {
                continue
            }
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            distinctCandidates.append(trimmed)
        }

        guard !distinctCandidates.isEmpty else {
            return "Slow the tempo on warm-up reps and own the exact target position."
        }

        let safeIndex = abs(rotationIndex) % distinctCandidates.count
        return distinctCandidates[safeIndex]
    }

    // MARK: - Helpers

    private static func analyzedSessions(from sessions: [Session], movement: MovementType) -> [Session] {
        sessions
            .filter { $0.movementType == movement && $0.score != nil }
            .sorted { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp > rhs.timestamp
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private static func judgesDepth(_ session: Session) -> Bool {
        guard let result = session.analysisResult else { return false }
        return IssueCoverage.judgesDepth(result, movement: session.movementType)
    }

    private static func bestScoredSession(in sortedNewestFirst: [Session]) -> Session? {
        sortedNewestFirst.max { lhs, rhs in
            let lhsScore = lhs.score ?? -.greatestFiniteMagnitude
            let rhsScore = rhs.score ?? -.greatestFiniteMagnitude
            if lhsScore != rhsScore {
                return lhsScore < rhsScore
            }
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp < rhs.timestamp
            }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }

    private static func dominantValue<T: Hashable>(in valuesNewestFirst: [T]) -> T? {
        guard !valuesNewestFirst.isEmpty else { return nil }
        var counts: [T: Int] = [:]
        var firstSeenIndex: [T: Int] = [:]
        for (index, value) in valuesNewestFirst.enumerated() {
            counts[value, default: 0] += 1
            if firstSeenIndex[value] == nil {
                firstSeenIndex[value] = index
            }
        }
        return counts.keys.max { lhs, rhs in
            let lhsCount = counts[lhs] ?? 0
            let rhsCount = counts[rhs] ?? 0
            if lhsCount != rhsCount {
                return lhsCount < rhsCount
            }
            // Prefer the most recently seen value on tie (smaller index in newest-first array).
            return (firstSeenIndex[lhs] ?? .max) > (firstSeenIndex[rhs] ?? .max)
        }
    }

    private static func goodUnitRate(for result: AnalysisResult) -> Double? {
        guard let summary = AnalysisSummaryBuilder.buildLegacy(from: result),
              summary.checkedUnits > 0 else {
            return nil
        }
        return Double(summary.goodUnits) / Double(summary.checkedUnits)
    }

    private static func actionableIssueKinds(in result: AnalysisResult) -> Set<MovementIssueKind> {
        var kinds = Set<MovementIssueKind>()
        for item in result.feedback {
            guard item.severity == .warning || item.severity == .critical else { continue }
            guard let kind = MovementIssueResolver.resolve(for: item) else { continue }
            guard !nonActionableCaptureIssueKinds.contains(kind) else { continue }
            kinds.insert(kind)
        }
        return kinds
    }

    private static func topRecurringIssue(in recentNewestFirst: [Session]) -> IssueAccumulator? {
        var accumulators: [MovementIssueKind: IssueAccumulator] = [:]

        for (index, session) in recentNewestFirst.enumerated() {
            guard let feedback = session.analysisResult?.feedback else { continue }
            let recencyWeight = index < lookbackRecencyWeights.count
                ? lookbackRecencyWeights[index]
                : (lookbackRecencyWeights.last ?? 0.40)

            for item in feedback {
                guard item.severity == .warning || item.severity == .critical else { continue }
                guard let kind = MovementIssueResolver.resolve(for: item) else { continue }
                guard !nonActionableCaptureIssueKinds.contains(kind) else { continue }

                let weight = item.severity == .critical ? criticalWeight : warningWeight
                var accumulator = accumulators[kind] ?? IssueAccumulator(kind: kind)
                accumulator.weightedBurden += weight * recencyWeight
                accumulator.sessionsSeen.insert(session.id)

                accumulators[kind] = accumulator
            }
        }

        // Compare only clips whose view could show the issue; otherwise a front view
        // would look like a drop in depth problems.
        for kind in accumulators.keys {
            let burdens = IssueCoverage.observableSessions(for: kind, in: recentNewestFirst)
                .map { IssueCoverage.burden(of: kind, in: $0) }
            let newest = burdens.prefix(2)
            let prior = burdens.dropFirst(2).prefix(3)
            accumulators[kind]?.newestWindowBurden = newest.reduce(0, +)
            accumulators[kind]?.newestWindowCount = newest.count
            accumulators[kind]?.priorWindowBurden = prior.reduce(0, +)
            accumulators[kind]?.priorWindowCount = prior.count
        }

        return accumulators.values.sorted { lhs, rhs in
            if lhs.weightedBurden != rhs.weightedBurden {
                return lhs.weightedBurden > rhs.weightedBurden
            }
            if lhs.sessionsSeen.count != rhs.sessionsSeen.count {
                return lhs.sessionsSeen.count > rhs.sessionsSeen.count
            }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }.first
    }

    private static func comparisonHeadline(
        isNewPersonalBest: Bool,
        isMatchedPersonalBest: Bool,
        scoreDelta: Double
    ) -> String {
        if isNewPersonalBest {
            return "New Personal Best!"
        }
        if isMatchedPersonalBest {
            return "Matched Personal Best"
        }
        let absDelta = abs(scoreDelta)
        let rounded = Int(absDelta.rounded())
        if rounded == 1 {
            return "1 pt from Personal Best"
        }
        if rounded == 0 {
            return String(format: "%.1f pts from Personal Best", absDelta)
        }
        return "\(rounded) pts from Personal Best"
    }

    private static func comparisonDetail(
        isNewPersonalBest: Bool,
        isMatchedPersonalBest: Bool,
        scoreDelta: Double,
        referenceBestScore: Double,
        resolvedTitles: [String]
    ) -> String {
        let bestInt = Int(referenceBestScore.rounded())
        var parts: [String] = []

        if isNewPersonalBest {
            let deltaText = formattedPoints(scoreDelta)
            parts.append("\(deltaText) pts above your previous best of \(bestInt)")
        } else if isMatchedPersonalBest {
            parts.append("Matched your top score of \(bestInt)")
        } else {
            parts.append("Personal best is \(bestInt)")
        }

        if resolvedTitles.count == 1, let first = resolvedTitles.first {
            parts.append("Resolved \(first)")
        } else if resolvedTitles.count > 1 {
            parts.append("Resolved \(resolvedTitles.count) prior issues")
        }

        return parts.joined(separator: " · ")
    }

    private static func formattedPoints(_ delta: Double) -> String {
        let rounded = delta.rounded()
        if abs(delta - rounded) < 0.05 {
            let intVal = Int(rounded)
            return intVal > 0 ? "+\(intVal)" : "\(intVal)"
        }
        return String(format: "%+.1f", delta)
    }

    private static func primaryCue(for kind: MovementIssueKind) -> String {
        MovementCueCatalog.entry(for: kind)?.quickFix
            ?? "Apply focused control on this pattern in your next session."
    }

    static func issueTitle(for kind: MovementIssueKind) -> String {
        if let entry = MovementCueCatalog.entry(for: kind) {
            return entry.headline
        }

        let raw = kind.rawValue
            .replacingOccurrences(of: "squat.", with: "")
            .replacingOccurrences(of: "muay_thai.", with: "")
            .replacingOccurrences(of: "running.", with: "")
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")

        return raw
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
    }

    private static func curatedAlternateCues(for kind: MovementIssueKind) -> [String] {
        switch kind {
        // Squat
        case .squatHeelsLift:
            return [
                "Screw your whole foot into the floor and feel heavy heels through the bottom.",
                "Pause 2 seconds at the bottom while keeping midfoot pressure locked.",
            ]
        case .squatKneeValgus:
            return [
                "Spread the floor apart with your feet as you drive out of the bottom.",
                "Push knees gently out toward your pinky toes while keeping big toes planted.",
            ]
        case .squatForwardLean:
            return [
                "Drive your upper back up into the bar out of the hole before extending hips.",
                "Lock ribs over pelvis with a 360° brace before unlocking the knees.",
            ]
        case .squatButtWink:
            return [
                "Stop 1 inch higher where your pelvis stays neutral and pause for 2 seconds.",
                "Brace hard with ribs stacked down before descending into the hole.",
            ]
        case .squatDepthTooShallow, .squatIncompleteROM, .squatDepthInconsistent:
            return [
                "Use a 3-second eccentric down to a repeatable crease-below-knee pause.",
                "Sit straight between your hips instead of cutting the bottom short.",
            ]
        case .squatHipShift:
            return [
                "Load both heels evenly on the descent and push the floor symmetrically on the way up.",
                "Take a brief pause at the bottom to verify centered hip pressure.",
            ]
        case .squatBraceLeak:
            return [
                "Breathe deep into your belt line and hold full tension until you pass the sticking point.",
                "Exhale only near lockout so trunk pressure never collapses mid-rep.",
            ]
        // Muay Thai
        case .muayThaiJabRearHandDropping:
            return [
                "Pin your rear thumb to your eyebrow every time the lead hand shoots out.",
                "Answer the phone with your rear glove before snapping the jab.",
            ]
        case .muayThaiJabPoorRetraction:
            return [
                "Pull the jab back faster than you threw it—treat it like touching a hot stove.",
                "Bring the lead knuckle straight back to your cheekbone on the same rail.",
            ]
        case .muayThaiCrossNoHipRotation:
            return [
                "Squash a bug with your rear ball of the foot so your hip arrives before your fist.",
                "Turn your rear shoulder past your chin while keeping your lead hand high.",
            ]
        case .muayThaiPostureForwardOverBase:
            return [
                "Keep your nose behind your lead knee and reach through your shoulder instead of leaning.",
                "Stay tall through your spine as if balancing a book on your crown.",
            ]
        case .muayThaiRoundhouseNoHipTurnover, .muayThaiRoundhouseNoArmCounterbalance:
            return [
                "Pivot your standing heel toward the target first so the kicking hip rolls all the way over.",
                "Whip your same-side arm down past your hip as your shin accelerates through.",
            ]
        case .muayThaiLeadHookArmOnly, .muayThaiLeadHookTooWide:
            return [
                "Keep your elbow bent at 90° and whip the hook from your lead hip and torso.",
                "Pivot your lead heel outward while keeping the punch tight in front of your chest.",
            ]
        // Running
        case .runningOverstriding:
            return [
                "Think of pulling your foot swiftly under your hips rather than reaching forward.",
                "Run quiet—shorten your stride until footfalls sound soft beneath your center of mass.",
            ]
        case .runningLowCadence:
            return [
                "Tap the ground lightly like running on hot coals to lift step turnover.",
                "Swing your elbows briskly back—quick arms automatically quicken leg cadence.",
            ]
        case .runningExcessiveForwardLean:
            return [
                "Imagine a string lifting the crown of your head while falling gently from the ankles.",
                "Keep hips tall and forward instead of folding at the waistband.",
            ]
        case .runningExcessiveVerticalOscillation:
            return [
                "Keep your head gliding smoothly under an imaginary low ceiling.",
                "Drive energy horizontally behind you instead of bouncing upward off the ground.",
            ]
        case .runningAsymmetricStride:
            return [
                "Count an even left-right rhythm and match push-off effort on both sides.",
                "Focus on smooth symmetrical arm swing to stabilize stride balance.",
            ]
        default:
            return []
        }
    }
}
