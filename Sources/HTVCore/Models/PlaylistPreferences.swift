import Foundation

public struct PlaylistPreferences: Codable, Hashable, Sendable {
    public var sources: [PlaylistSource]
    public var selectedPlaylistID: UUID?
    public var favoriteIDs: [UUID]
    public var favoriteGroupTitles: [String]
    public var lastPlayedPlaylistID: UUID?
    public var lastPlayedChannelID: UUID?

    public init(
        sources: [PlaylistSource] = [],
        selectedPlaylistID: UUID? = nil,
        favoriteIDs: [UUID] = [],
        favoriteGroupTitles: [String] = [],
        lastPlayedPlaylistID: UUID? = nil,
        lastPlayedChannelID: UUID? = nil
    ) {
        self.sources = sources
        self.selectedPlaylistID = selectedPlaylistID
        self.favoriteIDs = favoriteIDs
        self.favoriteGroupTitles = favoriteGroupTitles
        self.lastPlayedPlaylistID = lastPlayedPlaylistID
        self.lastPlayedChannelID = lastPlayedChannelID
    }

    private enum CodingKeys: String, CodingKey {
        case sources, selectedPlaylistID, favoriteIDs, favoriteGroupTitles, lastPlayedPlaylistID, lastPlayedChannelID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sources = try container.decodeIfPresent([PlaylistSource].self, forKey: .sources) ?? []
        selectedPlaylistID = try container.decodeIfPresent(UUID.self, forKey: .selectedPlaylistID)
        favoriteIDs = try container.decodeIfPresent([UUID].self, forKey: .favoriteIDs) ?? []
        favoriteGroupTitles = try container.decodeIfPresent([String].self, forKey: .favoriteGroupTitles) ?? []
        lastPlayedPlaylistID = try container.decodeIfPresent(UUID.self, forKey: .lastPlayedPlaylistID)
        lastPlayedChannelID = try container.decodeIfPresent(UUID.self, forKey: .lastPlayedChannelID)
    }
}
