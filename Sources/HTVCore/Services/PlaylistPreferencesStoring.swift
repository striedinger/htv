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
