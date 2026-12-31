//
//  KeychainItems.swift
//  Wevo
//

import Foundation
import Security

/// The items of one Keychain service, one per identity, synced through iCloud Keychain.
struct KeychainItems {
    let service: String

    private func query(_ extra: [String: Any]) -> CFDictionary {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        return base.merging(extra) { $1 } as CFDictionary
    }

    func add(_ data: Data, id: UUID) throws {
        let status = SecItemAdd(query([
            kSecAttrAccount as String: id.uuidString,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrSynchronizable as String: true
        ]), nil)
        if status == errSecDuplicateItem { throw KeychainError.duplicateItem }
        try check(status)
    }

    func data(id: UUID) throws -> Data {
        var result: AnyObject?
        try check(SecItemCopyMatching(query([
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]), &result))
        guard let data = result as? Data else { throw KeychainError.invalidData }
        return data
    }

    /// Items whose account is not an ID are left out: no version of the app writes those.
    func all() throws -> [(id: UUID, data: Data)] {
        var result: AnyObject?
        // Not `SynchronizableAny`: macOS then reports no match as errSecParam. `add` syncs every item.
        let status = SecItemCopyMatching(query([
            kSecAttrSynchronizable as String: true,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]), &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let items = result as? [[String: Any]] else { throw KeychainError.invalidData }
        return items.compactMap { item in
            guard let account = item[kSecAttrAccount as String] as? String, let id = UUID(uuidString: account) else {
                return nil
            }
            return (id, item[kSecValueData as String] as? Data ?? Data())
        }
    }

    func replace(_ data: Data, id: UUID) throws {
        try check(SecItemUpdate(
            query([kSecAttrAccount as String: id.uuidString]),
            [kSecValueData as String: data] as CFDictionary
        ))
    }

    private func check(_ status: OSStatus) throws {
        if status == errSecItemNotFound { throw KeychainError.itemNotFound }
        guard status == errSecSuccess else { throw KeychainError.unhandledError(status: status) }
    }
}
