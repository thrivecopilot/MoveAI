import SwiftUI
import UIKit

enum CoachTheme {
    /// Black, white and grey, plus one color. Yellow always means "fix this" and nothing else.
    enum Palette {
        static let background = dynamic(light: 0xFFFFFF, dark: 0x000000)
        static let tile = dynamic(light: 0xF1F1F3, dark: 0x1A1A1C)
        static let ink = dynamic(light: 0x0B0B0C, dark: 0xFFFFFF)
        static let muted = dynamic(light: 0x5E5E66, dark: 0xA9A9B0)
        /// Names of movements that are not selected. Large text only.
        static let faint = dynamic(light: 0x8C8C94, dark: 0x6E6E76)
        static let line = dynamic(light: 0xDEDEE2, dark: 0x303034)
        /// Text and icons on top of `ink`.
        static let inverse = dynamic(light: 0xFFFFFF, dark: 0x000000)
        /// The thing to fix. For marks, not for text: it is too light to read on white.
        static let fix = dynamic(light: 0xF0A400, dark: 0xFFD21F)
        /// `fix` on top of video, in light and dark mode.
        static let fixOnVideo = Color(uiColor: UIColor(hex: 0xFFD21F))
        /// Recording and deleting only.
        static let danger = dynamic(light: 0xD70015, dark: 0xFF453A)

        static let accent = ink
        static let energy = ink
        static let success = ink
        static let warning = fix

        static func accentForeground(for scheme: ColorScheme) -> Color { ink }
        static func canvas(for scheme: ColorScheme) -> Color { background }
        static func surfaceColor(for scheme: ColorScheme) -> Color { tile }
        static func surfaceFill(for scheme: ColorScheme) -> Color { tile }
        static func elevatedSurfaceFill(for scheme: ColorScheme) -> Color { tile }
        static func stroke(for scheme: ColorScheme) -> Color { line }

        static func secondarySurface(for scheme: ColorScheme) -> Color {
            ink.opacity(scheme == .dark ? 0.09 : 0.06)
        }

        static func chipBackground(_ tint: Color, for scheme: ColorScheme) -> Color {
            tint.opacity(scheme == .dark ? 0.16 : 0.10)
        }

        /// A score is a number, not a verdict, so it has no color of its own.
        static func scoreColor(_ score: Double) -> Color { ink }

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            Color(uiColor: UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
            })
        }
    }

    enum Typography {
        static let heroMetric = display(40)
        static let metricValue = display(24)
        static let screenTitle = display(32)
        static let sectionTitle = display(26)
        static let cardTitle = display(22)
        static let title = Font.system(size: 18, weight: .bold)
        static let subtitle = Font.system(size: 16, weight: .semibold)
        static let body = Font.system(size: 15, weight: .regular)
        static let meta = Font.system(size: 13, weight: .medium)
        static let caption = Font.system(size: 12, weight: .semibold)
        static let chip = Font.system(size: 13, weight: .semibold)
        static let eyebrow = Font.system(size: 13, weight: .medium)

        /// Condensed type for headlines and numbers. In views, prefer `coachDisplay(_:)`,
        /// which also follows the reader's text size.
        static func display(_ size: CGFloat) -> Font {
            .system(size: size, weight: .heavy).width(.condensed)
        }
    }

    enum Corners {
        static let card: CGFloat = 16
        static let control: CGFloat = 12
        static let chip: CGFloat = 999
    }

    enum Motion {
        static let quick = SwiftUI.Animation.easeInOut(duration: 0.16)
        static let standard = SwiftUI.Animation.easeInOut(duration: 0.24)
        static let spring = SwiftUI.Animation.spring(response: 0.30, dampingFraction: 0.86)
    }

    enum Surfaces {
        static let screenHorizontalPadding: CGFloat = 16
        static let screenVerticalPadding: CGFloat = 12
        static let sectionSpacing: CGFloat = 18
        static let groupSpacing: CGFloat = 12
        static let rowHorizontalPadding: CGFloat = 14
        static let rowVerticalPadding: CGFloat = 11
        static let rowMinHeight: CGFloat = 56
        static let rowCornerRadius: CGFloat = 12
        static let difficultyChipMinWidth: CGFloat = 104
        static let cardPadding: CGFloat = 16
        static let cardSpacing: CGFloat = 12
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

private struct CoachDisplayModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    func body(content: Content) -> some View {
        content.font(CoachTheme.Typography.display(size))
    }
}

extension View {
    /// Condensed headline type that grows with the reader's text size.
    func coachDisplay(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> some View {
        modifier(CoachDisplayModifier(size: size, relativeTo: style))
    }
}
