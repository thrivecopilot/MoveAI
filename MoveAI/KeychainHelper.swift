//
//  KeychainHelper.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import Security

class KeychainHelper: AppleAccountKeyValueStore {
    private let service: String

    init(service: String = "com.thrivecopilot.MoveAI") {
        self.service = service
    }
    
    // MARK: - Public Methods
    
    @discardableResult
    func save(_ data: String, forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let values = [kSecValueData as String: Data(data.utf8)]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = values[kSecValueData as String]
            status = SecItemAdd(item as CFDictionary, nil)
        }
        if status != errSecSuccess {
            // Some account keys are Apple identifiers. Do not print them.
            Log.auth.error("Keychain save failed, status: \(status)")
        }
        return status == errSecSuccess
    }

    func load(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecSuccess,
           let data = result as? Data,
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        
        return nil
    }
    
    func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        
        SecItemDelete(query as CFDictionary)
    }

    /// Remove only the items in this service, not other Keychain items.
    func deleteAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }
}
