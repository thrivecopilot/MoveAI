import SwiftUI
import UIKit

enum CoachHaptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct CoachScreenBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        CoachTheme.Palette.screenGradient(for: colorScheme)
            .ignoresSafeArea()
    }
}

/// Uppercase tracked micro-eyebrow label inspired by WHOOP/Strava telemetry headers.
struct CoachEyebrow: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text.uppercased())
            .font(CoachTheme.Typography.eyebrow)
            .tracking(1.1)
            .foregroundColor(color)
    }
}

/// Circular telemetry score ring with tabular numeric readout.
struct CoachScoreRing: View {
    @Environment(\.colorScheme) private var colorScheme

    let score: Double
    var size: CGFloat = 68
    var lineWidth: CGFloat = 6
    var showPercent: Bool = false

    private var clampedProgress: Double {
        max(0, min(1, score / 100.0))
    }

    private var ringColor: Color {
        CoachTheme.Palette.scoreColor(score)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                    lineWidth: lineWidth
                )

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    ringColor,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text("\(Int(score.rounded()))")
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary)
                if showPercent {
                    Text("%")
                        .font(.system(size: size * 0.16, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct CoachCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    var elevated: Bool = false
    var cornerRadius: CGFloat = CoachTheme.Corners.card
    var padding: CGFloat = CoachTheme.Surfaces.cardPadding
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        elevated
                            ? CoachTheme.Palette.elevatedSurfaceFill(for: colorScheme)
                            : CoachTheme.Palette.surfaceFill(for: colorScheme)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        elevated
                            ? CoachTheme.Palette.elevatedStroke(for: colorScheme)
                            : CoachTheme.Palette.stroke(for: colorScheme),
                        lineWidth: 1
                    )
            )
    }
}

struct CoachChip: View {
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    var tint: Color = CoachTheme.Palette.accent
    var minWidth: CGFloat? = nil
    var maxWidth: CGFloat? = nil
    var height: CGFloat = 28

    var body: some View {
        Text(title)
            .font(CoachTheme.Typography.chip)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .allowsTightening(true)
            .padding(.horizontal, 11)
            .frame(minWidth: minWidth, maxWidth: maxWidth)
            .frame(height: height)
            .foregroundColor(tint)
            .background(CoachTheme.Palette.chipBackground(tint, for: colorScheme))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(tint.opacity(colorScheme == .dark ? 0.25 : 0.18), lineWidth: 1)
            )
            .clipShape(Capsule(style: .continuous))
    }
}

struct CoachSectionHeader: View {
    let icon: String
    let title: String
    var tint: Color = CoachTheme.Palette.accent

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundColor(tint)
            Text(title)
                .font(CoachTheme.Typography.title)
            Spacer()
        }
    }
}

/// High-contrast solid athletic CTA (black label on electric accent).
struct CoachPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CoachTheme.Typography.subtitle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .foregroundColor(Color(red: 0.04, green: 0.05, blue: 0.07))
            .background(
                RoundedRectangle(cornerRadius: CoachTheme.Corners.control, style: .continuous)
                    .fill(CoachTheme.Palette.accent.opacity(configuration.isPressed ? 0.85 : 1.0))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(CoachTheme.Motion.quick, value: configuration.isPressed)
    }
}

struct CoachSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CoachTheme.Typography.subtitle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .foregroundColor(.primary)
            .background(
                RoundedRectangle(cornerRadius: CoachTheme.Corners.control, style: .continuous)
                    .fill(CoachTheme.Palette.secondarySurface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: CoachTheme.Corners.control, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(CoachTheme.Motion.quick, value: configuration.isPressed)
    }
}

struct CoachNavigationChromeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(colorScheme == .dark ? .dark : .light, for: .navigationBar)
            .tint(CoachTheme.Palette.accentForeground(for: colorScheme))
    }
}

extension View {
    func coachNavigationChrome() -> some View {
        modifier(CoachNavigationChromeModifier())
    }

    func coachScreenContainer() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CoachScreenBackground())
            .tint(CoachTheme.Palette.accent)
    }
}
