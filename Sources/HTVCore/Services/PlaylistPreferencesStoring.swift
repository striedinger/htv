import Foundation

public protocol PlaylistPreferencesStoring: Sendable {
    func loadPreferences() async throws -> PlaylistPreferences?
    func save(_ preferences: PlaylistPreferences) async throws
    func clear() async throws
}

public actor InMemoryPlaylistPreferencesStore: PlaylistPreferencesStoring {
    private var preferences: PlaylistPreferences?

    public init(preferences: PlaylistPreferences? = nil) {
        self.preferences = preferences
    }

    public func loadPreferences() async throws -> PlaylistPreferences? {
        preferences
    }

    public func save(_ preferences: PlaylistPreferences) async throws {
        self.preferences = preferences
    }

    public func clear() async throws {
        preferences = nil
    }
}

public actor UserDefaultsPlaylistPreferencesStore: PlaylistPreferencesStoring {
    private let userDefaults: UserDefaults
    private let key: String
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        userDefaults: UserDefaults = .standard,
        key: String = "htv.playlist.preferences"
    ) {
        self.userDefaults = userDefaults
        self.key = key
    }

    public func loadPreferences() async throws -> PlaylistPreferences? {
        guard let data = userDefaults.data(forKey: key) else {
            return nil
        }

        return try decoder.decode(PlaylistPreferences.self, from: data)
    }

    public func save(_ preferences: PlaylistPreferences) async throws {
        let data = try encoder.encode(preferences)
        userDefaults.set(data, forKey: key)
    }

    public func clear() async throws {
        userDefaults.removeObject(forKey: key)
    }
}
