//
//  AppleSignInStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI
import AuthenticationServices

struct AppleSignInStepView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var appleAuthManager: AppleAuthManager
    let onSignInSuccess: () -> Void

    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        OnboardingPage {
            CoachHeadline(
                text: "Sign in",
                detail: "Your clips stay on this phone. Signing in only shares your name and email with the app.",
                size: 64
            )
            if let errorMessage {
                Text(errorMessage)
                    .font(.body)
                    .foregroundColor(CoachTheme.Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            if isSigningIn {
                ProgressView()
            }
            SignInWithAppleButton(
                onRequest: { request in
                    request.requestedScopes = [.fullName, .email]
                },
                onCompletion: { result in
                    handleSignInResult(result)
                }
            )
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 54)
            .clipShape(Capsule())
            .disabled(isSigningIn)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Onboarding.signIn)
    }

    private func handleSignInResult(_ result: Result<ASAuthorization, Error>) {
        isSigningIn = true
        errorMessage = nil

        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                handleSignInError("Invalid credential type")
                return
            }

            let userIdentifier = appleIDCredential.user
            let email = appleIDCredential.email
            let fullName = appleIDCredential.fullName

            appleAuthManager.saveUserData(
                userIdentifier: userIdentifier,
                email: email,
                fullName: fullName
            )

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                isSigningIn = false
                onSignInSuccess()
            }

        case .failure(let error):
            handleSignInError(error.localizedDescription)
        }
    }

    private func handleSignInError(_ message: String) {
        DispatchQueue.main.async {
            isSigningIn = false
            errorMessage = message
        }
    }
}

#Preview {
    AppleSignInStepView(
        appleAuthManager: AppleAuthManager(),
        onSignInSuccess: {}
    )
}
