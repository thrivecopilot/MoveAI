import Foundation

protocol AppleAccountKeyValueStore {
    @discardableResult func save(_ value: String, forKey key: String) -> Bool
    func load(forKey key: String) -> String?
    func delete(forKey key: String)
    func deleteAll()
}

struct AppleUser {
    let identifier: String
    let email: String?
    let fullName: String?

    var displayName: String { fullName ?? email ?? "User" }
}

/// Only the active credential grants a session. Apple's first-sign-in-only
/// names live in a separate Keychain service, indexed by the verified user ID.
struct AppleAccountStore {
    let session: AppleAccountKeyValueStore
    let names: AppleAccountKeyValueStore

    private let identifierKey = "apple_user_identifier"
    private let emailKey = "apple_user_email"
    private let legacyNameKey = "apple_user_full_name"

    func signedInUser() -> AppleUser? {
        guard let id = session.load(forKey: identifierKey), !id.isEmpty else { return nil }
        var name = names.load(forKey: id)
        if let legacy = session.load(forKey: legacyNameKey) {
            // Older versions kept the name alongside the active credential.
            // Never adopt an unscoped name for a newly supplied identifier.
            if name != nil || names.save(legacy, forKey: id) {
                session.delete(forKey: legacyNameKey)
            }
            name = name ?? legacy
        }
        return AppleUser(identifier: id, email: session.load(forKey: emailKey), fullName: name)
    }

    func signIn(identifier: String, email: String?, name: String?) -> AppleUser {
        let previous = signedInUser()
        // Clear session-only values before replacing the active identifier.
        let sameAccount = previous?.identifier == identifier
        if !sameAccount {
            signOut()
        }
        session.save(identifier, forKey: identifierKey)
        if let email { session.save(email, forKey: emailKey) }
        let supplied = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved: String?
        if let supplied, !supplied.isEmpty {
            names.save(supplied, forKey: identifier)
            resolved = supplied
        } else {
            resolved = names.load(forKey: identifier) ?? (sameAccount ? previous?.fullName : nil)
        }
        let resolvedEmail = email ?? (sameAccount ? previous?.email : nil)
        return AppleUser(identifier: identifier, email: resolvedEmail, fullName: resolved)
    }

    func signOut() {
        session.delete(forKey: identifierKey)
        session.delete(forKey: emailKey)
        session.delete(forKey: legacyNameKey)
    }

    func forgetName(for identifier: String) { names.delete(forKey: identifier) }

    // "Delete Everything" is device-wide, including names of signed-out accounts.
    func deleteAllRememberedNames() { names.deleteAll() }
}
