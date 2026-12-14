import Foundation
import SwiftUI

struct IssueSummaryTabView: View {
    @Environment(\.colorScheme) private var colorScheme

    let issues: [IssueSummary]
    let selectedIssueId: UUID?
    var isCompact: Bool = false
    let onSelectIssue: (IssueSummary) -> Void
    let onSelectOccurrence: (IssueSummary, IssueOccurrence) -> Void

    var body: some View {
        ScrollView {
            if issues.isEmpty {
                emptyStateView
            } else {
                LazyVStack(spacing: isCompact ? 8 : 12) {
                    ForEach(issues) { issue in
                        IssueSummaryCard(
                            issue: issue,
                            isSelected: issue.id == selectedIssueId,
                            isCompact: isCompact,
                            onSelectIssue: onSelectIssue,
                            onSelectOccurrence: onSelectOccurrence
                        )
                    }
                }
                .padding(.horizontal, isCompact ? 14 : 16)
                .padding(.vertical, isCompact ? 8 : 14)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Issues.root)
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if isCompact {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(CoachTheme.Palette.success.opacity(0.14))
                        .frame(width: 40, height: 40)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(CoachTheme.Palette.success)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("No issues yet")
                        .font(CoachTheme.Typography.subtitle)
                        .foregroundColor(.primary)
                        .accessibilityIdentifier(AccessibilityID.Issues.emptyText)
                    Text("Every detected moment in this clip looked clean.")
                        .font(CoachTheme.Typography.meta)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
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
                    .stroke(CoachTheme.Palette.success.opacity(0.28), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 32))
                    .foregroundColor(CoachTheme.Palette.success)
                Text("No issues yet")
                    .font(CoachTheme.Typography.subtitle)
                    .foregroundColor(.primary)
                    .accessibilityIdentifier(AccessibilityID.Issues.emptyText)
                Text("Every detected moment in this clip looked clean.")
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 24)
        }
    }
}

private struct IssueSummaryCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let issue: IssueSummary
    let isSelected: Bool
    var isCompact: Bool = false
    let onSelectIssue: (IssueSummary) -> Void
    let onSelectOccurrence: (IssueSummary, IssueOccurrence) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 6 : 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: isCompact ? 2 : 4) {
                    Text(issue.title)
                        .font(CoachTheme.Typography.subtitle)
                        .foregroundColor(.primary)
                        .lineLimit(isCompact ? 1 : 2)

                    Text(issue.category.displayName.uppercased())
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 0)

                severityPill(issue.severity)
            }

            if isCompact {
                HStack(spacing: 8) {
                    if let metric = primaryMetric(from: issue.worstOccurrence.metrics) {
                        compactMetricPill(metric)
                    } else if let quickFix = issue.cues.first?.shortText, !quickFix.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "bolt.fill")
                                .font(.caption2)
                                .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                            Text(quickFix)
                                .font(.caption.weight(.medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    if let firstOcc = issue.occurrences.first {
                        Button {
                            CoachHaptics.selection()
                            onSelectOccurrence(issue, firstOcc)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                                Text(timeString(firstOcc.time))
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                            .foregroundColor(.primary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                if let quickFix = issue.cues.first?.shortText, !quickFix.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .font(.caption2)
                            .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                            .padding(.top, 2)
                        Text(quickFix)
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }

                if let metric = primaryMetric(from: issue.worstOccurrence.metrics) {
                    metricMiniCard(metric)
                }

                HStack(spacing: 8) {
                    Text("\(issue.momentsCount) moment\(issue.momentsCount == 1 ? "" : "s")")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)
                    if let worstValue = issue.worstValue {
                        Text("·")
                            .foregroundColor(.secondary)
                        Text("Worst \(worstValue)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                    }
                }

                timestampChips
            }
        }
        .padding(.vertical, isCompact ? 10 : 14)
        .padding(.horizontal, isCompact ? 12 : 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isSelected ? CoachTheme.Palette.accent.opacity(0.6) : CoachTheme.Palette.stroke(for: colorScheme),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            CoachHaptics.selection()
            onSelectIssue(issue)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(AccessibilityID.Issues.issueCard).\(issue.id.uuidString)")
    }

    private func primaryMetric(from metrics: [FeedbackMetric]) -> FeedbackMetric? {
        let priority: [FeedbackMetricKind] = [
            .runningCadenceSpm,
            .runningTorsoLeanDegrees,
            .runningVerticalOscillationRatio,
            .runningStrideSymmetryRatio,
            .runningOverstrideRatio,
            .squatTorsoInstabilityDegrees,
            .squatTorsoBiasDegrees,
            .squatBalanceDriftShinLengths
        ]
        for kind in priority {
            if let metric = metrics.first(where: { $0.kind == kind }) {
                return metric
            }
        }
        return metrics.first
    }

    
    private func compactMetricPill(_ metric: FeedbackMetric) -> some View {
        HStack(spacing: 5) {
            Text(metricTitle(metric).uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(.secondary)
            Text(metricValue(metric))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(.primary)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
        .overlay(
            Capsule().stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
        )
        .clipShape(Capsule())
        .accessibilityIdentifier("IssueMetricCard")
    }

    private func metricMiniCard(_ metric: FeedbackMetric) -> some View {
        let title = metricTitle(metric)
        let value = metricValue(metric)

        return VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .cornerRadius(10)
        .accessibilityIdentifier("IssueMetricCard")
    }

    private func metricTitle(_ metric: FeedbackMetric) -> String {
        let base: String
        switch metric.kind {
        case .squatTorsoBiasDegrees:
            base = "Torso bias"
        case .squatTorsoInstabilityDegrees:
            base = "Torso instability"
        case .squatBalanceDriftShinLengths:
            base = "Balance drift"
        case .runningCadenceSpm:
            base = "Cadence"
        case .runningTorsoLeanDegrees:
            base = "Torso lean"
        case .runningVerticalOscillationRatio:
            base = "Vertical oscillation"
        case .runningStrideSymmetryRatio:
            base = "Stride symmetry"
        case .runningOverstrideRatio:
            base = "Overstride"
        case .muayThaiRearHandGuardDistanceRatio:
            base = "Rear-hand guard distance"
        case .muayThaiTorsoForwardLeanDegrees:
            base = "Torso forward lean"
        case .muayThaiShoulderGuardGapRatio:
            base = "Shoulder guard gap"
        case .muayThaiJabReturnPathDeviationRatio:
            base = "Jab return path deviation"
        case .muayThaiJabRetractionLagRatio:
            base = "Jab retraction lag"
        case .muayThaiHipRotationDegrees:
            base = "Hip rotation"
        case .muayThaiShoulderRotationDegrees:
            base = "Shoulder rotation"
        case .muayThaiOverreachRatio:
            base = "Overreach"
        case .muayThaiLeadArmArcRatio:
            base = "Lead arm arc"
        case .muayThaiBodyRotationDegrees:
            base = "Body rotation"
        case .muayThaiKneeChamberRatio:
            base = "Knee chamber"
        case .muayThaiKneeDriveForwardRatio:
            base = "Knee drive forward"
        case .muayThaiHipThrustRatio:
            base = "Hip thrust"
        case .muayThaiAnkleCrossRatio:
            base = "Ankle cross ratio"
        default:
            base = metric.kind.rawValue
        }
        if let phase = metric.phase {
            return "\(base) (\(phaseLabel(phase)))"
        }
        return base
    }

    private func metricValue(_ metric: FeedbackMetric) -> String {
        switch metric.unit {
        case .degrees:
            return String(format: "%+.1f°", metric.value)
        case .shinLengths:
            return String(format: "%.2f shin lengths", metric.value)
        case .percent:
            return String(format: "%.0f%%", metric.value)
        case .ratio:
            return String(format: "%.2f", metric.value)
        case .count:
            return String(format: "%.0f", metric.value)
        case .unknown:
            return String(format: "%.2f", metric.value)
        }
    }

    private func phaseLabel(_ phase: SquatPhaseType) -> String {
        switch phase {
        case .setup: return "setup"
        case .descent: return "descent"
        case .bottom: return "bottom"
        case .ascent: return "ascent"
        }
    }

    private var timestampChips: some View {
        let displayed = Array(issue.occurrences.prefix(4))
        let remaining = max(0, issue.occurrences.count - displayed.count)
        
        return FlowLayout(spacing: 6) {
            ForEach(displayed) { occ in
                Button {
                    CoachHaptics.selection()
                    onSelectOccurrence(issue, occ)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                        Text(timeString(occ.time))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .foregroundColor(.primary)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            
            if remaining > 0 {
                Text("+\(remaining)")
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.05))
                    .foregroundColor(.secondary)
                    .cornerRadius(6)
            }
        }
    }
    
    private func severityPill(_ severity: FeedbackSeverity) -> some View {
        Text(severity.displayName.uppercased())
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(severityColor(severity).opacity(0.2))
            .foregroundColor(severityColor(severity))
            .cornerRadius(8)
    }
    
    private func severityColor(_ severity: FeedbackSeverity) -> Color {
        switch severity {
        case .critical: return Color(red: 1.0, green: 0.42, blue: 0.42)
        case .warning: return Color(red: 1.0, green: 0.68, blue: 0.3)
        case .good: return Color(red: 0.16, green: 0.97, blue: 0.65)
        case .excellent: return Color(red: 0.24, green: 0.86, blue: 1.0)
        }
    }
    
    private func timeString(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        let s = Int(t) % 60
        return String(format: "%d:%02d", m, s)
    }
}

#if DEBUG
#Preview("Issues Summary Tab") {
    IssueSummaryTabView(
        issues: IssueSummaryBuilder.from(PreviewData.analysisResult().feedback),
        selectedIssueId: nil,
        onSelectIssue: { _ in },
        onSelectOccurrence: { _, _ in }
    )
}
#endif
