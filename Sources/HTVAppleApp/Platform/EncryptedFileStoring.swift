import CryptoKit
import Foundation
import HTVCore
import Security

public actor EncryptedJSONPlaylistCacheStore: PlaylistCacheStoring {
    private let fileURL: URL
    private let playlistsDirectoryURL: URL
    private let keyStore: SecureStorageKeyStore
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var savedFingerprints: [UUID: PlaylistFingerprint] = [:]

    public init(fileURL: URL, keyStore: SecureStorageKeyStore = SecureStorageKeyStore()) {
        self.fileURL = fileURL
        playlistsDirectoryURL = fileURL.deletingLastPathComponent().appendingPathComponent("playlists", isDirectory: true)
        self.keyStore = keyStore
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    public func loadCache() async throws -> PlaylistCache? {
        try removeLegacyPlaintextCache()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let encrypted = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        let data = try await decrypt(encrypted)

        if let manifest = try? decoder.decode(PlaylistCacheManifest.self, from: data) {
            var playlists: [Playlist] = []
            playlists.reserveCapacity(manifest.playlistIDs.count)
            for id in manifest.playlistIDs {
                let itemURL = playlistFileURL(for: id)
                guard FileManager.default.fileExists(atPath: itemURL.path) else { continue }
                let itemEncrypted = try Data(contentsOf: itemURL, options: .mappedIfSafe)
                let itemData = try await decrypt(itemEncrypted)
                let playlist = try decoder.decode(Playlist.self, from: itemData)
                playlists.append(playlist)
                savedFingerprints[id] = PlaylistFingerprint(playlist: playlist)
            }
            return PlaylistCache(cachedAt: manifest.cachedAt, playlists: playlists)
        }

        return try decoder.decode(PlaylistCache.self, from: data)
    }

    public func save(_ cache: PlaylistCache) async throws {
        try FileManager.default.createDirectory(at: playlistsDirectoryURL, withIntermediateDirectories: true)

        let activeIDs = Set(cache.playlists.map(\.id))
        for playlist in cache.playlists {
            let fingerprint = PlaylistFingerprint(playlist: playlist)
            let itemURL = playlistFileURL(for: playlist.id)
            if savedFingerprints[playlist.id] != fingerprint || !FileManager.default.fileExists(atPath: itemURL.path) {
                let itemData = try encoder.encode(playlist)
                try await writeEncrypted(itemData, to: itemURL)
                savedFingerprints[playlist.id] = fingerprint
            }
        }

        if let existingFiles = try? FileManager.default.contentsOfDirectory(at: playlistsDirectoryURL, includingPropertiesForKeys: nil) {
            for url in existingFiles where url.pathExtension == "enc" {
                let stem = url.deletingPathExtension().lastPathComponent
                if let id = UUID(uuidString: stem), !activeIDs.contains(id) {
                    try? FileManager.default.removeItem(at: url)
                    savedFingerprints.removeValue(forKey: id)
                }
            }
        }

        let manifest = PlaylistCacheManifest(cachedAt: cache.cachedAt, playlistIDs: cache.playlists.map(\.id))
        let manifestData = try encoder.encode(manifest)
        try await writeEncrypted(manifestData, to: fileURL)
    }

    public func clear() async throws {
        try removeLegacyPlaintextCache()
        savedFingerprints.removeAll()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        if FileManager.default.fileExists(atPath: playlistsDirectoryURL.path) {
            try FileManager.default.removeItem(at: playlistsDirectoryURL)
        }
    }

    private func playlistFileURL(for id: UUID) -> URL {
        playlistsDirectoryURL.appendingPathComponent("\(id.uuidString).enc", isDirectory: false)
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

    private func writeEncrypted(_ data: Data, to destination: URL) async throws {
        let key = try await keyStore.loadOrCreateKey()
        guard let encrypted = try AES.GCM.seal(data, using: key).combined else {
            throw SecureStorageError.invalidEncryptedData
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encrypted.write(to: destination, options: .atomic)
    }
}

private struct PlaylistCacheManifest: Codable {
    let cachedAt: Date
    let playlistIDs: [UUID]
}

private struct PlaylistFingerprint: Equatable {
    let title: String
    let loadedAt: Date
    let channelCount: Int

    init(playlist: Playlist) {
        title = playlist.title
        loadedAt = playlist.loadedAt
        channelCount = playlist.channels.count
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
            appLocalized("Could not encrypt stored playlist data.")
        case let .keychain(status):
            appLocalized("Could not access secure storage (\(Int(status))).")
        }
    }
}

public enum PlaylistPreferencesFile {
    public static func defaultURL(fileManager: FileManager = .default) -> URL {
        PlaylistCacheFile.defaultURL(fileManager: fileManager).deletingLastPathComponent()
            .appendingPathComponent("playlist-preferences.enc", isDirectory: false)
    }
}
