import SwiftUI

struct CueOverlayView: View {
    let overlay: CoachingCueOverlay

    private let background = Color(red: 0.045, green: 0.052, blue: 0.070).opacity(0.92)
    private let stroke = Color.white.opacity(0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: severityIcon(overlay.severity))
                    .font(.caption.weight(.bold))
                    .foregroundColor(severityColor(overlay.severity))
                Text(overlay.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .accessibilityIdentifier(AccessibilityID.CueOverlay.title)
                Spacer(minLength: 0)
            }

            Text("Quick fix: \(overlay.cue.shortText)")
                .font(.caption.weight(.medium))
                .foregroundColor(.white.opacity(0.90))
                .lineLimit(2)
                .accessibilityIdentifier(AccessibilityID.CueOverlay.quickFix)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(background)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(severityColor(overlay.severity).opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.CueOverlay.root)
    }

    private func severityIcon(_ severity: FeedbackSeverity) -> String {
        switch severity {
        case .critical: return "exclamationmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .good, .excellent: return "checkmark.circle.fill"
        }
    }

    private func severityColor(_ severity: FeedbackSeverity) -> Color {
        switch severity {
        case .critical: return CoachTheme.Palette.danger
        case .warning: return CoachTheme.Palette.warning
        case .good: return CoachTheme.Palette.success
        case .excellent: return CoachTheme.Palette.accent
        }
    }
}
