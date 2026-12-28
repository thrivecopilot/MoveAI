import SwiftUI

enum CoachTheme {
    enum Palette {
        // High-energy athletic telemetry accents (WHOOP / Strava inspired)
        static let accent = Color(red: 0.13, green: 0.83, blue: 0.93)         // Electric telemetry cyan (#22D3EE)
        static let energy = Color(red: 0.99, green: 0.30, blue: 0.01)         // Strava signal orange (#FC4C02)
        static let success = Color(red: 0.13, green: 0.77, blue: 0.37)        // Optimal green (#22C55E)
        static let warning = Color(red: 0.96, green: 0.62, blue: 0.04)        // Caution amber (#F59E0B)
        static let danger = Color(red: 0.94, green: 0.27, blue: 0.27)         // Critical crimson (#EF4444)

        /// Adaptive accent for text & icons so Light Mode stays legible.
        static func accentForeground(for scheme: ColorScheme) -> Color {
            scheme == .dark ? accent : Color(red: 0.03, green: 0.57, blue: 0.70)
        }

        /// Deep matte obsidian canvas in dark mode; clean alabaster in light mode.
        static func canvas(for scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color(red: 0.04, green: 0.047, blue: 0.063)   // #0A0C10
                : Color(red: 0.96, green: 0.965, blue: 0.975)   // #F5F6F9
        }

        static func screenGradient(for scheme: ColorScheme) -> LinearGradient {
            if scheme == .dark {
                return LinearGradient(
                    colors: [
                        Color(red: 0.045, green: 0.055, blue: 0.075),
                        Color(red: 0.035, green: 0.042, blue: 0.056),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            return LinearGradient(
                colors: [
                    Color(red: 0.965, green: 0.97, blue: 0.98),
                    Color(red: 0.945, green: 0.955, blue: 0.97),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// Matte carbon card surface — crisp, flat, zero muddy gradients.
        static func surfaceColor(for scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color(red: 0.082, green: 0.094, blue: 0.122)  // #15181F
                : Color.white
        }

        static func elevatedSurfaceColor(for scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color(red: 0.106, green: 0.125, blue: 0.165)  // #1B202A
                : Color.white
        }

        static func surfaceFill(for scheme: ColorScheme) -> LinearGradient {
            let base = surfaceColor(for: scheme)
            return LinearGradient(
                colors: [base, base],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        static func elevatedSurfaceFill(for scheme: ColorScheme) -> LinearGradient {
            if scheme == .dark {
                return LinearGradient(
                    colors: [
                        Color(red: 0.115, green: 0.138, blue: 0.185),
                        Color(red: 0.086, green: 0.102, blue: 0.138),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            return LinearGradient(
                colors: [
                    Color.white,
                    Color(red: 0.95, green: 0.97, blue: 0.99),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        static func stroke(for scheme: ColorScheme) -> Color {
            scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
        }

        static func elevatedStroke(for scheme: ColorScheme) -> Color {
            scheme == .dark ? Color.white.opacity(0.13) : Color.black.opacity(0.09)
        }

        static func chromeBackground(for scheme: ColorScheme) -> Color {
            scheme == .dark
                ? Color(red: 0.045, green: 0.052, blue: 0.070).opacity(0.96)
                : Color.white.opacity(0.96)
        }

        static func secondarySurface(for scheme: ColorScheme) -> Color {
            scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045)
        }

        static func chipBackground(_ tint: Color, for scheme: ColorScheme) -> Color {
            scheme == .dark ? tint.opacity(0.16) : tint.opacity(0.13)
        }

        static func scoreColor(_ score: Double) -> Color {
            if score >= 80 { return success }
            if score >= 60 { return warning }
            return danger
        }

        static func scoreColor(_ score: Int) -> Color {
            scoreColor(Double(score))
        }
    }

    enum Typography {
        static let heroMetric = Font.system(size: 40, weight: .bold, design: .rounded)
        static let metricValue = Font.system(size: 24, weight: .bold, design: .rounded)
        static let screenTitle = Font.system(size: 30, weight: .bold, design: .rounded)
        static let sectionTitle = Font.system(size: 24, weight: .bold)
        static let cardTitle = Font.system(size: 20, weight: .bold)
        static let title = Font.system(size: 18, weight: .bold)
        static let subtitle = Font.system(size: 16, weight: .semibold)
        static let body = Font.system(size: 15, weight: .regular)
        static let meta = Font.system(size: 13, weight: .medium)
        static let caption = Font.system(size: 12, weight: .semibold)
        static let chip = Font.system(size: 12, weight: .semibold)
        static let eyebrow = Font.system(size: 11, weight: .bold)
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
