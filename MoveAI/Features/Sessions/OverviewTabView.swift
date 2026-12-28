//
//  OverviewTabView.swift
//  MoveAI
//
//  Overview tab: score, rep summary, top fixes (technique/safety).
//

import SwiftUI

struct OverviewTabView: View {
    @Environment(\.colorScheme) private var colorScheme

    let analysisResult: AnalysisResult
    var isCompact: Bool = false
    /// When set, the auto-detected technique row offers a Change action
    /// (re-analyzes existing poses with an explicit technique).
    var onChangeTechnique: (() -> Void)? = nil
    /// Optional personal-best comparison rendered only in expanded overview state.
    var personalBestComparison: SessionComparisonInsight? = nil

    private static let nonActionableMuayThaiIssueKinds: Set<MovementIssueKind> = [
        .muayThaiCaptureQualityLimited,
        .muayThaiAnalysisCoverageLimited,
    ]

    private static let nonActionableCoverageIssueKinds: Set<MovementIssueKind> = [
        .squatCameraAngleLimited,
        .muayThaiCaptureQualityLimited,
        .muayThaiAnalysisCoverageLimited,
        .runningCaptureQualityLimited,
    ]

    private struct DetectionStatusInfo {
        let label: String
        let color: Color
        let note: String
    }

    private var summary: AnalysisSummary? {
        guard let summary = AnalysisSummaryBuilder.buildLegacy(from: analysisResult) else {
            return nil
        }

        if summary.totalUnits <= 0 && summary.warningEvents <= 0 {
            return nil
        }

        return summary
    }

    private func summaryValueText(_ summary: AnalysisSummary) -> String {
        var text = "\(summary.totalUnits) total  ·  \(summary.goodUnits) good  ·  \(summary.unitsNeedingAttention) need attention"

        if summary.warningEvents > 0 {
            let label = summary.warningEvents == 1 ? "warning" : "warnings"
            text += "  ·  \(summary.warningEvents) \(label)"
        }

        return text
    }

    private var detectionStatus: DetectionStatusInfo? {
        guard summary?.unitKind == .strike else { return nil }

        let qualityItems = analysisResult.feedback.filter {
            guard let kind = $0.issueKind else { return false }
            return Self.nonActionableMuayThaiIssueKinds.contains(kind)
        }

        if let quality = qualityItems.first(where: { $0.issueKind == .muayThaiCaptureQualityLimited }) {
            if quality.severity == .critical {
                return DetectionStatusInfo(label: "Failed", color: .red, note: quality.message)
            }
            return DetectionStatusInfo(label: "Limited", color: .orange, note: quality.message)
        }

        if let coverage = qualityItems.first(where: { $0.issueKind == .muayThaiAnalysisCoverageLimited }) {
            return DetectionStatusInfo(label: "Limited", color: .orange, note: coverage.message)
        }

        return DetectionStatusInfo(
            label: "Ready",
            color: .green,
            note: "Core Muay Thai checks ran with sufficient capture quality."
        )
    }

    var body: some View {
        Group {
            if isCompact {
                compactBody
            } else {
                fullBody
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("WorkoutSummaryScreen")
    }

    private var fullBody: some View {
        ScrollView {
            VStack(spacing: 16) {
                scoreAndSummaryRow
                personalBestComparisonSection
                cameraCoverageSection
                detectedTechniqueSection
                detectionStatusSection
                topFixesSection
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private var personalBestComparisonSection: some View {
        if let comparison = personalBestComparison {
            let accentTint: Color = {
                if comparison.isNewPersonalBest { return CoachTheme.Palette.success }
                if comparison.isMatchedPersonalBest { return CoachTheme.Palette.accentForeground(for: colorScheme) }
                if comparison.scoreDelta >= -5 { return CoachTheme.Palette.warning }
                return CoachTheme.Palette.accentForeground(for: colorScheme)
            }()

            let iconName: String = {
                if comparison.isNewPersonalBest { return "trophy.fill" }
                if comparison.isMatchedPersonalBest { return "equal.circle.fill" }
                return "chart.bar.xaxis"
            }()

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: iconName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(accentTint)
                        .frame(width: 28, height: 28)
                        .background(CoachTheme.Palette.chipBackground(accentTint, for: colorScheme))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        CoachEyebrow(
                            text: comparison.isNewPersonalBest ? "New Personal Best" : "vs. Personal Best",
                            color: accentTint
                        )

                        Text(comparison.headline)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)

                        Text(comparison.detail)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(comparison.formattedScoreDelta)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(accentTint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(CoachTheme.Palette.chipBackground(accentTint, for: colorScheme))
                            .clipShape(Capsule())

                        if let rateDelta = comparison.formattedGoodUnitRateDelta {
                            Text("\(rateDelta) clean")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if !comparison.resolvedIssueTitles.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(Array(comparison.resolvedIssueTitles.prefix(2)), id: \.self) { title in
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption2)
                                    .foregroundColor(CoachTheme.Palette.success)
                                Text("Cleared: \(title)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(CoachTheme.Palette.chipBackground(CoachTheme.Palette.success, for: colorScheme))
                            .clipShape(Capsule())
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        comparison.isNewPersonalBest
                            ? CoachTheme.Palette.success.opacity(0.35)
                            : CoachTheme.Palette.stroke(for: colorScheme),
                        lineWidth: 1
                    )
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("WorkoutSummary.PersonalBestSection")
        }
    }

    @ViewBuilder
    private var cameraCoverageSection: some View {
        let cameraWarning = analysisResult.feedback.first { $0.issueKind == .squatCameraAngleLimited }

        if let cameraWarning {
            coverageCalloutCard(
                title: "Limited Camera Coverage",
                detail: cameraWarning.message,
                accentColor: CoachTheme.Palette.warning
            )
        } else if analysisResult.cameraAngle == .front {
            coverageCalloutCard(
                title: "Front View Analysis",
                detail: "Knee tracking & alignment checked. Film from a side or 45° diagonal angle to also evaluate squat depth and torso lean.",
                accentColor: CoachTheme.Palette.accentForeground(for: colorScheme)
            )
        } else if analysisResult.cameraAngle == .diagonal {
            coverageCalloutCard(
                title: "Diagonal (3/4) View",
                detail: "Squat depth and knee tracking evaluated from your 45° camera angle.",
                accentColor: CoachTheme.Palette.accentForeground(for: colorScheme)
            )
        }
    }

    private func coverageCalloutCard(title: String, detail: String, accentColor: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "camera.viewfinder")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(accentColor)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)

                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(accentColor.opacity(0.28), lineWidth: 1)
        )
        .accessibilityIdentifier("WorkoutSummary.CameraCoverageSection")
    }

    /// Auto-detection is a guess; surface it (with confidence) and let the user
    /// correct it instead of silently coaching the wrong technique.
    private var detectedTechniqueSection: some View {
        guard let detected = analysisResult.detectedTechnique else {
            return AnyView(EmptyView())
        }

        let confidenceText: String? = analysisResult.detectionConfidence.map {
            "\(Int(($0 * 100).rounded()))% confidence"
        }

        return AnyView(
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.subheadline)
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Detected: \(detected.displayName)")
                        .font(.subheadline.weight(.semibold))
                    if let confidenceText {
                        Text(confidenceText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let onChangeTechnique {
                    Button("Change", action: onChangeTechnique)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("WorkoutSummary.ChangeTechniqueButton")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
            .accessibilityIdentifier("WorkoutSummary.DetectedTechniqueSection")
        )
    }

    private var compactBody: some View {
        VStack(spacing: 0) {
            scoreAndSummaryRow
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var scoreAndSummaryRow: some View {
        let overviewSummary = summary
        let scoreInt = Int(analysisResult.score.rounded())
        let ringSize: CGFloat = isCompact ? 46 : 54
        let ringFont: CGFloat = isCompact ? 17 : 20
        return AnyView(
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: isCompact ? 2 : 4) {
                    ZStack {
                        Circle()
                            .stroke(
                                colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                                lineWidth: isCompact ? 4.5 : 5
                            )
                        Circle()
                            .trim(from: 0, to: max(0, min(1, analysisResult.score / 100.0)))
                            .stroke(
                                CoachTheme.Palette.scoreColor(analysisResult.score),
                                style: StrokeStyle(lineWidth: isCompact ? 4.5 : 5, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))

                        Text("\(scoreInt)")
                            .font(.system(size: ringFont, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(CoachTheme.Palette.scoreColor(analysisResult.score))
                            .accessibilityIdentifier("WorkoutSummary.ScoreValue")
                    }
                    .frame(width: ringSize, height: ringSize)

                    Text("Score")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("WorkoutSummary.ScoreTitle")
                }
                .padding(.horizontal, isCompact ? 8 : 10)
                .padding(.vertical, isCompact ? 5 : 6)
                .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let overviewSummary {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            sectionLabel(overviewSummary.unitKind.summaryTitle)
                                .accessibilityIdentifier("WorkoutSummary.RepSummaryTitle")
                            Spacer(minLength: 0)
                            Text(scoreTierLabel(analysisResult.score))
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                                .foregroundColor(CoachTheme.Palette.scoreColor(analysisResult.score))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(CoachTheme.Palette.scoreColor(analysisResult.score).opacity(0.15))
                                .clipShape(Capsule())
                        }
                        Text(summaryValueText(overviewSummary))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(isCompact ? 2 : 3)
                            .accessibilityIdentifier("WorkoutSummary.RepSummaryValue")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        sectionLabel("Form Rating")
                        Text(scoreTierLabel(analysisResult.score))
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(CoachTheme.Palette.scoreColor(analysisResult.score))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(isCompact ? 10 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
        )
    }

    private func scoreTierLabel(_ score: Double) -> String {
        if score >= 85 { return "ELITE" }
        if score >= 75 { return "SOLID" }
        if score >= 60 { return "BUILDING" }
        return "NEEDS WORK"
    }

    private var detectionStatusSection: some View {
        guard let status = detectionStatus else {
            return AnyView(EmptyView())
        }

        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Detection Status")
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(status.color)
                        .frame(width: 8, height: 8)
                    Text(status.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(status.color)
                    Spacer(minLength: 0)
                }
                Text(status.note)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
            .accessibilityIdentifier("WorkoutSummary.DetectionStatusSection")
        )
    }

    private var topFixesSection: some View {
        let issues = analysisResult.feedback.filter {
            guard ($0.severity == .warning || $0.severity == .critical) else { return false }
            guard let kind = $0.issueKind else { return true }
            return !Self.nonActionableCoverageIssueKinds.contains(kind)
        }
        let wins = analysisResult.feedback.filter { $0.severity == .excellent || $0.severity == .good }
        if issues.isEmpty && wins.isEmpty {
            return AnyView(
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundColor(CoachTheme.Palette.success)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Clean Execution")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                        Text("No form issues were flagged across the checked metrics in this clip.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(CoachTheme.Palette.success.opacity(0.28), lineWidth: 1)
                )
                .accessibilityIdentifier("WorkoutSummary.CleanExecutionSection")
            )
        }

        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Top Fixes")
                    .accessibilityIdentifier("WorkoutSummary.TopFixesTitle")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(issues.prefix(2).enumerated()), id: \.offset) { index, item in
                        row(
                            text: item.message,
                            icon: "exclamationmark.triangle.fill",
                            color: .orange,
                            identifier: "WorkoutSummary.IssueRow.\(index)"
                        )
                        if item.id != issues.prefix(2).last?.id {
                            Divider().padding(.vertical, 6)
                        }
                    }
                    ForEach(Array(wins.prefix(1).enumerated()), id: \.offset) { index, item in
                        if !issues.prefix(2).isEmpty {
                            Divider().padding(.vertical, 6)
                        }
                        row(
                            text: item.message,
                            icon: "checkmark.circle.fill",
                            color: .green,
                            identifier: "WorkoutSummary.WinRow.\(index)"
                        )
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
            .accessibilityIdentifier("WorkoutSummary.TopFixesSection")
        )
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption)
            .fontWeight(.medium)
            .foregroundColor(.secondary)
    }

    private func row(text: String, icon: String, color: Color, identifier: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(color)
                .frame(width: 20, alignment: .center)
            Text(text)
                .font(.subheadline)
                .foregroundColor(.primary)
                .accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
        }
    }
}

#if DEBUG
#Preview("Overview tab") {
    OverviewTabView(analysisResult: PreviewData.analysisResult())
}
#endif
