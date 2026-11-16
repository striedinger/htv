import CryptoKit
import Foundation
import HTVCore
import Security

public actor EncryptedJSONPlaylistCacheStore: PlaylistCacheStoring {
    private let fileURL: URL
    private let keyStore: SecureStorageKeyStore
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL, keyStore: SecureStorageKeyStore = SecureStorageKeyStore()) {
        self.fileURL = fileURL
        self.keyStore = keyStore
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    public func loadCache() async throws -> PlaylistCache? {
        try removeLegacyPlaintextCache()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let encrypted = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        let data = try await decrypt(encrypted)
        return try decoder.decode(PlaylistCache.self, from: data)
    }

    public func save(_ cache: PlaylistCache) async throws {
        let data = try encoder.encode(cache)
        try await writeEncrypted(data)
    }

    public func clear() async throws {
        try removeLegacyPlaintextCache()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }

    private func removeLegacyPlaintextCache() throws {
        let legacyURL = fileURL.deletingLastPathComponent().appendingPathComponent("playlist-cache.json")
        guard FileManager.default.fileExists(atPath: legacyURL.path) else { return }
        try FileManager.default.removeItem(at: legacyURL)
    }

    private func decrypt(_ encrypted: Data) async throws -> Data {
        let key = try await keyStore.loadOrCreateKey()
        return try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: key)
    }

    private func writeEncrypted(_ data: Data) async throws {
        let key = try await keyStore.loadOrCreateKey()
        guard let encrypted = try AES.GCM.seal(data, using: key).combined else {
            throw SecureStorageError.invalidEncryptedData
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encrypted.write(to: fileURL, options: .atomic)
    }
}

public actor EncryptedJSONPlaylistPreferencesStore: PlaylistPreferencesStoring {
    private let fileURL: URL
    private let keyStore: SecureStorageKeyStore
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL, keyStore: SecureStorageKeyStore = SecureStorageKeyStore()) {
        self.fileURL = fileURL
        self.keyStore = keyStore
    }

    public func loadPreferences() async throws -> PlaylistPreferences? {
        UserDefaults.standard.removeObject(forKey: "htv.playlist.preferences")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let encrypted = try Data(contentsOf: fileURL)
        let key = try await keyStore.loadOrCreateKey()
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: key)
        return try decoder.decode(PlaylistPreferences.self, from: data)
    }

    public func save(_ preferences: PlaylistPreferences) async throws {
        let data = try encoder.encode(preferences)
        let key = try await keyStore.loadOrCreateKey()
        guard let encrypted = try AES.GCM.seal(data, using: key).combined else {
            throw SecureStorageError.invalidEncryptedData
        }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encrypted.write(to: fileURL, options: .atomic)
    }

    public func clear() async throws {
        UserDefaults.standard.removeObject(forKey: "htv.playlist.preferences")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

public actor SecureStorageKeyStore {
    private let service: String
    private let account: String

    public init(service: String = "com.hstriedinger.htv.storage", account: String = "playlist-encryption-key") {
        self.service = service
        self.account = account
    }

    func loadOrCreateKey() throws -> SymmetricKey {
        if let existing = try loadKeyData() {
            return SymmetricKey(data: existing)
        }

        let key = SymmetricKey(size: .bits256)
        let data = key.withUnsafeBytes { Data($0) }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData: data,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw SecureStorageError.keychain(status)
        }
        return key
    }

    public func clear() throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecureStorageError.keychain(status)
        }
    }

    private func loadKeyData() throws -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data else {
            throw SecureStorageError.keychain(status)
        }
        return data
    }
}

public enum SecureStorageError: LocalizedError {
    case invalidEncryptedData
    case keychain(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .invalidEncryptedData:
            "Could not encrypt stored playlist data."
        case let .keychain(status):
            "Could not access secure storage (\(status))."
        }
    }
}

public enum PlaylistPreferencesFile {
    public static func defaultURL(fileManager: FileManager = .default) -> URL {
        PlaylistCacheFile.defaultURL(fileManager: fileManager).deletingLastPathComponent()
            .appendingPathComponent("playlist-preferences.enc", isDirectory: false)
    }
}
