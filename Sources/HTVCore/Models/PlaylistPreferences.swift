import Foundation

public struct PlaylistPreferences: Codable, Hashable, Sendable {
    public var sources: [PlaylistSource]
    public var selectedPlaylistID: UUID?
    public var favoriteIDs: [UUID]
    public var favoriteGroupTitles: [String]
    public var favoriteGroupsBySource: [UUID: [String]]
    public var lastPlayedPlaylistID: UUID?
    public var lastPlayedChannelID: UUID?
    public var recentChannelIDs: [UUID]

    public init(
        sources: [PlaylistSource] = [],
        selectedPlaylistID: UUID? = nil,
        favoriteIDs: [UUID] = [],
        favoriteGroupTitles: [String] = [],
        favoriteGroupsBySource: [UUID: [String]] = [:],
        lastPlayedPlaylistID: UUID? = nil,
        lastPlayedChannelID: UUID? = nil,
        recentChannelIDs: [UUID] = []
    ) {
        self.sources = sources
        self.selectedPlaylistID = selectedPlaylistID
        self.favoriteIDs = favoriteIDs
        self.favoriteGroupTitles = favoriteGroupTitles
        self.favoriteGroupsBySource = favoriteGroupsBySource
        self.lastPlayedPlaylistID = lastPlayedPlaylistID
        self.lastPlayedChannelID = lastPlayedChannelID
        self.recentChannelIDs = recentChannelIDs
    }

    private enum CodingKeys: String, CodingKey {
        case sources
        case selectedPlaylistID
        case favoriteIDs
        case favoriteGroupTitles
        case favoriteGroupsBySource
        case lastPlayedPlaylistID
        case lastPlayedChannelID
        case recentChannelIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sources = try container.decodeIfPresent([PlaylistSource].self, forKey: .sources) ?? []
        selectedPlaylistID = try container.decodeIfPresent(UUID.self, forKey: .selectedPlaylistID)
        favoriteIDs = try container.decodeIfPresent([UUID].self, forKey: .favoriteIDs) ?? []
        favoriteGroupTitles = try container.decodeIfPresent([String].self, forKey: .favoriteGroupTitles) ?? []
        favoriteGroupsBySource = try container.decodeIfPresent([UUID: [String]].self, forKey: .favoriteGroupsBySource) ?? [:]
        lastPlayedPlaylistID = try container.decodeIfPresent(UUID.self, forKey: .lastPlayedPlaylistID)
        lastPlayedChannelID = try container.decodeIfPresent(UUID.self, forKey: .lastPlayedChannelID)
        recentChannelIDs = try container.decodeIfPresent([UUID].self, forKey: .recentChannelIDs) ?? []
    }
}
