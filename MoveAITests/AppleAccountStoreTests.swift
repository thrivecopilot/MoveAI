import XCTest
@testable import MoveAI

final class AppleAccountStoreTests: XCTestCase {
    private final class Memory: AppleAccountKeyValueStore {
        var values: [String: String] = [:]
        func save(_ value: String, forKey key: String) -> Bool { values[key] = value; return true }
        func load(forKey key: String) -> String? { values[key] }
        func delete(forKey key: String) { values[key] = nil }
        func deleteAll() { values.removeAll() }
    }

    func testSignOutClearsSessionButMissingAndBlankAppleNamesRestore() {
        let session = Memory(), names = Memory()
        let first = AppleAccountStore(session: session, names: names)
        _ = first.signIn(identifier: "a", email: "a@example.invalid", name: "Example A")
        first.signOut()
        for absent in [nil, "", "  "] as [String?] {
            let returning = AppleAccountStore(session: session, names: names)
            XCTAssertNil(returning.signedInUser())
            let user = returning.signIn(identifier: "a", email: nil, name: absent)
            XCTAssertEqual(user.displayName, "Example A")
            XCTAssertNil(user.email)
            XCTAssertEqual(returning.signedInUser()?.displayName, "Example A")
            returning.signOut()
        }
    }

    func testSwitchingAccountsNeverReusesAnotherNameOrEmail() {
        let store = AppleAccountStore(session: Memory(), names: Memory())
        _ = store.signIn(identifier: "a", email: "a@example.invalid", name: "Example A")
        let other = store.signIn(identifier: "b", email: nil, name: nil)
        XCTAssertEqual(other.displayName, "User")
        XCTAssertNil(other.email)
        XCTAssertEqual(store.signedInUser()?.displayName, "User")
        _ = store.signIn(identifier: "b", email: nil, name: "Example B")
        store.signOut()
        XCTAssertEqual(store.signIn(identifier: "a", email: nil, name: nil).displayName, "Example A")
    }

    func testUpgradeRetainsOnlyTheLegacySessionsOwnName() {
        let session = Memory(), names = Memory()
        session.values = ["apple_user_identifier": "a", "apple_user_full_name": "Old name"]
        let store = AppleAccountStore(session: session, names: names)
        XCTAssertEqual(store.signedInUser()?.displayName, "Old name")
        XCTAssertNil(session.load(forKey: "apple_user_full_name"))
        store.signOut()
        session.values["apple_user_full_name"] = "Orphaned"
        XCTAssertEqual(store.signIn(identifier: "b", email: nil, name: nil).displayName, "User")
        XCTAssertEqual(store.signIn(identifier: "a", email: nil, name: nil).displayName, "Old name")
    }

    func testRevokedNameIsForgottenWithoutChangingAnotherAccountsName() {
        let store = AppleAccountStore(session: Memory(), names: Memory())
        _ = store.signIn(identifier: "a", email: nil, name: "Example A")
        _ = store.signIn(identifier: "b", email: nil, name: "Example B")
        store.forgetName(for: "b")
        store.signOut()
        XCTAssertEqual(store.signIn(identifier: "b", email: nil, name: nil).displayName, "User")
        XCTAssertEqual(store.signIn(identifier: "a", email: nil, name: nil).displayName, "Example A")
    }

    func testDeleteEverythingRemovesNamesForActiveAndSignedOutAccounts() {
        let session = Memory(), names = Memory()
        let store = AppleAccountStore(session: session, names: names)
        _ = store.signIn(identifier: "a", email: nil, name: "Example A")
        store.signOut()
        _ = store.signIn(identifier: "b", email: nil, name: "Example B")
        store.deleteAllRememberedNames()
        store.signOut()
        XCTAssertTrue(session.values.isEmpty)
        XCTAssertTrue(names.values.isEmpty)
        for id in ["a", "b"] {
            XCTAssertEqual(store.signIn(identifier: id, email: nil, name: nil).displayName, "User")
        }
    }
}
