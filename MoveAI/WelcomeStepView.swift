//
//  WelcomeStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI

struct WelcomeStepView: View {
    @Environment(\.colorScheme) private var colorScheme
    var onContinue: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 16)

            CoachCard(elevated: true) {
                VStack(alignment: .leading, spacing: 14) {
                    CoachEyebrow(text: "AI Movement Telemetry", color: CoachTheme.Palette.accentForeground(for: colorScheme))

                    Text("Welcome to MoveAI")
                        .font(CoachTheme.Typography.screenTitle)

                    Text("Film your training and get instant, frame-by-frame biomechanical coaching tailored to your proportions.")
                        .font(CoachTheme.Typography.body)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            CoachCard {
                VStack(spacing: 16) {
                    FeatureRow(
                        icon: "video.badge.waveform",
                        title: "On-Device Pose Tracking",
                        description: "Private, low-latency joint analysis right on your iPhone"
                    )

                    FeatureRow(
                        icon: "target",
                        title: "Actionable Coaching Cues",
                        description: "Severity-ranked form fixes with timestamped playback"
                    )

                    FeatureRow(
                        icon: "chart.xyaxis.line",
                        title: "Measurable Progress",
                        description: "Track form scores and movement trends across sessions"
                    )
                }
            }

            Spacer(minLength: 12)

            if let onContinue {
                Button("Get Started", action: onContinue)
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .accessibilityIdentifier("Onboarding.Welcome.Continue")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Onboarding.welcome)
    }
}

struct FeatureRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let icon: String
    let title: String
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(CoachTheme.Typography.subtitle)
                Text(description)
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
    }
}

#Preview {
    WelcomeStepView(onContinue: {})
        .preferredColorScheme(.dark)
}
