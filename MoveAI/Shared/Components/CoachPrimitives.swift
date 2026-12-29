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
    var body: some View {
        CoachTheme.Palette.background
            .ignoresSafeArea()
    }
}

/// A score out of 100 in a ring. White when it sits on video.
struct CoachScoreRing: View {
    let score: Double
    var size: CGFloat = 54
    var lineWidth: CGFloat = 4
    var isOnVideo = false

    private var color: Color { isOnVideo ? .white : CoachTheme.Palette.ink }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(isOnVideo ? 0.3 : 0.14), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, score / 100)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(score.rounded()))")
                .font(CoachTheme.Typography.display(size * 0.42))
                .monospacedDigit()
                .foregroundColor(color)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score \(Int(score.rounded())) out of 100")
    }
}

/// The one main action on a screen.
struct CoachPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .padding(.horizontal, 16)
            .foregroundColor(CoachTheme.Palette.inverse)
            .background(Capsule().fill(CoachTheme.Palette.ink))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(CoachTheme.Motion.quick, value: configuration.isPressed)
    }
}

struct CoachSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .foregroundColor(CoachTheme.Palette.ink)
            .background(Capsule().fill(CoachTheme.Palette.tile))
            .opacity(configuration.isPressed ? 0.7 : 1)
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

    /// Keeps scrolled content from showing through the clock on screens without a navigation bar.
    func coachStatusBarCover() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear
                .frame(height: 0)
                .background(CoachTheme.Palette.background, ignoresSafeAreaEdges: .top)
        }
    }

    func coachScreenContainer() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CoachScreenBackground())
            .tint(CoachTheme.Palette.accent)
    }
}

enum CoachNavigationBarAppearance {
    /// Gives navigation titles the same condensed type as the rest of the app.
    @MainActor
    static func install() {
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFont.systemFont(ofSize: 36, weight: .heavy, width: .condensed)]
        bar.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 18, weight: .bold, width: .condensed)]
    }
}
