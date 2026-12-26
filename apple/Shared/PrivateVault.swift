import Foundation
import Security
import TwogetherKit

/// Only session, sealed draft, pending invitation and a pre-reveal snapshot can persist.
/// All keys are scoped to this bundle. No iCloud sync or clear-text defaults.
struct PrivateVault {
    private let service: String

    init(namespace: String = "") {
        service = (Bundle.main.bundleIdentifier ?? "app.twogether") + ".private.v1" + namespace
    }

    private func item(_ name: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name
        ]
        #if os(macOS) && DEBUG
        // The ad hoc Mac target has no provisioned access group. Use the
        // local login keychain for this target only. Never use UserDefaults.
        query[kSecUseDataProtectionKeychain as String] = false
        #else
        query[kSecAttrSynchronizable as String] = false
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        #endif
        return query
    }

    func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T? {
        var query = item(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data else { throw ServiceError("secure_storage") }
        return try JSONDecoder().decode(T.self, from: bytes)
    }

    func save<T: Encodable>(_ value: T, _ name: String) throws {
        var query = item(name)
        var changes: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(value)]
        #if !os(macOS) || !DEBUG
        changes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            query.merge(changes) { _, new in new }
            status = SecItemAdd(query as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ServiceError("secure_storage") }
    }

    func remove(_ name: String) throws {
        let status = SecItemDelete(item(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ServiceError("secure_storage") }
    }
}
