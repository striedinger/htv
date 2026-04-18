import Foundation

public struct PlaylistCache: Codable, Hashable, Sendable {
    public var cachedAt: Date
    public var playlists: [Playlist]

    public init(cachedAt: Date = .now, playlists: [Playlist] = []) {
        self.cachedAt = cachedAt
        self.playlists = playlists
    }
}
