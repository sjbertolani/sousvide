import Foundation
import Security

@MainActor public protocol PairingKeyStore: AnyObject {
    func load(for device: UUID) throws -> Data?
    func save(_ key: Data, for device: UUID) throws
    func remove(for device: UUID) throws
}

public struct KeyStoreError: Error, LocalizedError {
    let status: OSStatus
    public var errorDescription: String? { "Unable to access the local pairing key (\(status))." }
}

@MainActor public final class KeychainKeyStore: PairingKeyStore {
    private let service: String
    public init(service: String = "com.sjbertolani.OfflineJoule.pairing") { self.service = service }
    private func query(_ device: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: device.uuidString,
         kSecAttrSynchronizable as String: false]
    }
    public func load(for device: UUID) throws -> Data? {
        var attributes = query(device)
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeyStoreError(status: status) }
        return result as? Data
    }
    public func save(_ key: Data, for device: UUID) throws {
        var attributes = query(device)
        attributes[kSecValueData as String] = key
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let updated = SecItemUpdate(query(device) as CFDictionary, [kSecValueData as String: key] as CFDictionary)
            guard updated == errSecSuccess else { throw KeyStoreError(status: updated) }
        } else if status != errSecSuccess { throw KeyStoreError(status: status) }
    }
    public func remove(for device: UUID) throws {
        let status = SecItemDelete(query(device) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyStoreError(status: status) }
    }
}

@MainActor public final class MemoryKeyStore: PairingKeyStore {
    private var keys: [UUID: Data]
    public init(keys: [UUID: Data] = [:]) { self.keys = keys }
    public func load(for device: UUID) throws -> Data? { keys[device] }
    public func save(_ key: Data, for device: UUID) throws { keys[device] = key }
    public func remove(for device: UUID) throws { keys.removeValue(forKey: device) }
}
