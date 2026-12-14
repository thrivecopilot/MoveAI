//
//  OnboardingFlowView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI

struct OnboardingFlowView: View {
    @Binding var isSignedIn: Bool
    @Binding var hasHealthPermissions: Bool

    @State private var currentStep = 0
    @EnvironmentObject private var appleAuthManager: AppleAuthManager
    @State private var healthManager = HealthManager()

    private let steps = ["Welcome", "Apple Sign In", "Health Permissions", "Personal Info"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(0..<steps.count, id: \.self) { index in
                        Capsule()
                            .fill(index <= currentStep ? CoachTheme.Palette.accent : Color.white.opacity(0.14))
                            .frame(height: 4)
                            .animation(CoachTheme.Motion.standard, value: currentStep)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .accessibilityIdentifier(AccessibilityID.Onboarding.progress)

                TabView(selection: $currentStep) {
                    WelcomeStepView(onContinue: { moveToNextStep() })
                        .tag(0)
                        .accessibilityIdentifier(AccessibilityID.Onboarding.welcome)

                    AppleSignInStepView(
                        appleAuthManager: appleAuthManager,
                        onSignInSuccess: {
                            isSignedIn = true
                            moveToNextStep()
                        }
                    )
                    .tag(1)
                    .accessibilityIdentifier(AccessibilityID.Onboarding.signIn)

                    HealthPermissionStepView(
                        healthManager: healthManager,
                        onPermissionGranted: {
                            moveToNextStep()
                        }
                    )
                    .tag(2)
                    .accessibilityIdentifier(AccessibilityID.Onboarding.health)

                    PersonalInfoStepView(
                        onComplete: {
                            hasHealthPermissions = true
                        }
                    )
                    .tag(3)
                    .accessibilityIdentifier(AccessibilityID.Onboarding.personalInfo)
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                .animation(CoachTheme.Motion.standard, value: currentStep)
            }
            .navigationBarHidden(true)
            .coachScreenContainer()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.Onboarding.root)
        }
    }

    private func moveToNextStep() {
        CoachHaptics.selection()
        withAnimation(CoachTheme.Motion.standard) {
            currentStep = min(currentStep + 1, steps.count - 1)
        }
    }
}

#Preview {
    OnboardingFlowView(
        isSignedIn: .constant(false),
        hasHealthPermissions: .constant(false)
    )
    .environmentObject(AppleAuthManager())
    .preferredColorScheme(.dark)
}
