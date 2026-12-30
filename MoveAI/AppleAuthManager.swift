//
//  AppleAuthManager.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import Combine
import AuthenticationServices

@MainActor
class AppleAuthManager: ObservableObject {
    @Published var isSignedIn = false
    @Published var currentUser: AppleUser?

    private let accounts = AppleAccountStore(
        session: KeychainHelper(),
        names: KeychainHelper(service: "com.thrivecopilot.MoveAI.apple-names")
    )

    init() {
        currentUser = accounts.signedInUser()
        isSignedIn = currentUser != nil
    }

    func saveUserData(userIdentifier: String, email: String?, fullName: PersonNameComponents?) {
        currentUser = accounts.signIn(
            identifier: userIdentifier, email: email,
            name: fullName.map { PersonNameComponentsFormatter().string(from: $0) }
        )
        isSignedIn = true
    }

    func signOut() {
        accounts.signOut()
        currentUser = nil
        isSignedIn = false
    }

    func deleteAccountData() {
        accounts.deleteAllRememberedNames()
        signOut()
    }

    func credentialRevoked() {
        if let identifier = currentUser?.identifier {
            accounts.forgetName(for: identifier)
        }
        signOut()
    }

    /// Sign out if the stored Apple ID credential has been revoked or no longer
    /// exists. Apple requires apps using Sign in with Apple to handle revocation.
    /// No-op when there is no stored credential (e.g. UI-test sessions that set
    /// the onboarding flag without a real sign-in).
    func validateCredentialState() async {
        await validateCredentialState { identifier, completion in
            ASAuthorizationAppleIDProvider().getCredentialState(forUserID: identifier) { state, error in
                completion(state, error)
            }
        }
    }

    // Inject the callback boundary so validation errors can be tested without Apple servers.
    func validateCredentialState(
        using getCredentialState: (String, @escaping (ASAuthorizationAppleIDProvider.CredentialState, Error?) -> Void) -> Void
    ) async {
        guard let identifier = currentUser?.identifier else { return }
        let state: ASAuthorizationAppleIDProvider.CredentialState? = await withCheckedContinuation { continuation in
            getCredentialState(identifier) { state, error in
                // A failed check is not proof of revocation: the state may be a
                // default value, so neither sign out nor erase the remembered name.
                continuation.resume(returning: error == nil ? state : nil)
            }
        }

        guard let state, currentUser?.identifier == identifier else { return }
        switch state {
        case .revoked, .notFound:
            credentialRevoked()
        case .authorized, .transferred:
            break
        @unknown default:
            break
        }
    }
}
