import CryptoKit
import Foundation
import Security
import TwogetherKit

/// Keep private drafts and session material separate from ordinary preferences.
/// All keys are scoped to this bundle. No iCloud sync or clear-text defaults.
struct PrivateVault {
    private let service: String
    private let drafts: URL

    init(namespace: String = "", draftDirectory: URL? = nil) {
        drafts = draftDirectory ?? URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "app.twogether", directoryHint: .isDirectory)
            .appending(path: "Protected drafts", directoryHint: .isDirectory)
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

extension PrivateVault {
    /// Keychain items are intentionally small. Large Unicode drafts and audio
    /// are sealed into a no-backup file. The random file ID and key live only
    /// in the account-scoped Keychain item, separate from the encrypted bytes.
    private struct Receipt: Codable {
        let id: UUID
        let material: Data
        var key: SymmetricKey { SymmetricKey(data: material) }
        init() {
            id = UUID()
            material = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        }
    }

    func saveDraft(_ draft: PrivateDraft, for name: String) throws {
        try seal(draft, for: name)
    }

    func seal<T: Encodable>(_ draft: T, for name: String) throws {
        do {
            let handle = name + ".sealed"
            let existing = try read(Receipt.self, handle)
            let receipt = existing ?? Receipt()
            var directory = drafts
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            var resources = URLResourceValues()
            resources.isExcludedFromBackup = true
            try directory.setResourceValues(resources)
            let bytes = try JSONEncoder().encode(draft)
            let sealed = try AES.GCM.seal(bytes, using: receipt.key, authenticating: Data(name.utf8))
            guard let payload = sealed.combined else { throw ServiceError("secure_storage") }
            let destination = directory.appending(path: receipt.id.uuidString)
            #if os(iOS)
            try payload.write(to: destination, options: [.atomic, .completeFileProtection])
            #else
            try payload.write(to: destination, options: .atomic)
            #endif
            if existing == nil {
                do { try save(receipt, handle) }
                catch {
                    try? FileManager.default.removeItem(at: destination)
                    throw error
                }
            }
            try remove(name)
        } catch { throw ServiceError("secure_storage") }
    }

    func readDraft(for name: String) throws -> PrivateDraft? {
        try unseal(PrivateDraft.self, for: name)
    }

    func unseal<T: Decodable>(_ type: T.Type, for name: String) throws -> T? {
        do {
            guard let receipt = try read(Receipt.self, name + ".sealed") else {
                return try read(type, name)
            }
            let bytes = try Data(contentsOf: drafts.appending(path: receipt.id.uuidString))
            let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: receipt.key,
                                         authenticating: Data(name.utf8))
            return try JSONDecoder().decode(type, from: clear)
        } catch { throw ServiceError("secure_storage") }
    }

    func removeDraft(for name: String) throws {
        let handle = name + ".sealed"
        let receipt = try read(Receipt.self, handle)
        try remove(handle)
        try remove(name)
        if let receipt {
            let url = drafts.appending(path: receipt.id.uuidString)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }
}
