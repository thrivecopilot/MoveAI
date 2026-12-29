//
//  WelcomeStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI

/// The first screen: what the app does, in one line and three facts.
struct WelcomeStepView: View {
    var onContinue: (() -> Void)?

    var body: some View {
        OnboardingPage {
            CoachHeadline(text: "Film a set. Fix one thing.", size: 64)
            VStack(spacing: 0) {
                CoachRow(title: "Prop up your phone", detail: "Side-on, with your whole body in frame")
                CoachRow(title: "See the one thing to fix", detail: "At the moment it happens, with a cue for the next set")
                CoachRow(title: "Watch it go away", detail: "Your first clip next to your latest")
            }
        } actions: {
            if let onContinue {
                Button("Get started", action: onContinue)
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .accessibilityIdentifier("Onboarding.Welcome.Continue")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Onboarding.welcome)
    }
}

/// Words at the top, buttons at the bottom. Scrolls when large text needs the room.
struct OnboardingPage<Content: View, Actions: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                actions
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(CoachTheme.Palette.background)
        }
        .background(CoachTheme.Palette.background)
    }
}

#Preview {
    WelcomeStepView(onContinue: {})
}
