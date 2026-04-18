import Foundation

public struct PlaylistPreferences: Codable, Hashable, Sendable {
    public var sources: [PlaylistSource]
    public var selectedPlaylistID: UUID?
    public var favoriteIDs: [UUID]

    public init(
        sources: [PlaylistSource] = [],
        selectedPlaylistID: UUID? = nil,
        favoriteIDs: [UUID] = []
    ) {
        self.sources = sources
        self.selectedPlaylistID = selectedPlaylistID
        self.favoriteIDs = favoriteIDs
    }
}
