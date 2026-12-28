import Foundation

public enum PlaylistSourceKind: String, Codable, Hashable, CaseIterable, Sendable {
    case demo
    case remote
    case pasted
    case xtream
}

public struct XtreamCredentials: Codable, Hashable, Sendable {
    public var server: String
    public var username: String
    public var password: String

    public init(server: String, username: String, password: String) {
        self.server = server
        self.username = username
        self.password = password
    }

    public var baseURL: URL? {
        var cleaned = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.contains("://") {
            cleaned = "http://\(cleaned)"
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: cleaned)
    }
}

public struct PlaylistSource: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: PlaylistSourceKind
    public var value: String?
    public var xtreamCredentials: XtreamCredentials?

    public init(id: UUID = UUID(), kind: PlaylistSourceKind, value: String? = nil, xtreamCredentials: XtreamCredentials? = nil) {
        self.id = id
        self.kind = kind
        self.value = value
        self.xtreamCredentials = xtreamCredentials
    }

    public static let demo = PlaylistSource(
        id: UUID(uuid: (0x48, 0x54, 0x56, 0x00, 0x00, 0x00, 0x50, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01)),
        kind: .demo
    )

    public static func remote(_ url: URL) -> PlaylistSource {
        PlaylistSource(kind: .remote, value: url.absoluteString)
    }

    public static func pasted(_ content: String) -> PlaylistSource {
        PlaylistSource(kind: .pasted, value: content)
    }

    public static func xtream(_ credentials: XtreamCredentials) -> PlaylistSource {
        PlaylistSource(kind: .xtream, xtreamCredentials: credentials)
    }

    public var displayName: String {
        switch kind {
        case .demo: coreLocalized("Demo")
        case .remote: value.flatMap { URL(string: $0)?.host } ?? coreLocalized("M3U Playlist")
        case .pasted: coreLocalized("Pasted Playlist")
        case .xtream: xtreamCredentials?.baseURL?.host ?? xtreamCredentials?.server ?? coreLocalized("Xtream")
        }
    }

    public func matches(_ other: PlaylistSource) -> Bool {
        if id == other.id {
            return true
        }
        guard kind == other.kind else { return false }
        switch kind {
        case .demo:
            return false
        case .remote:
            let lhs = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rhs = other.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lhs != nil && lhs == rhs
        case .pasted:
            let lhs = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rhs = other.value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return lhs != nil && lhs == rhs
        case .xtream:
            guard let lhs = xtreamCredentials, let rhs = other.xtreamCredentials else { return false }
            let lhsBase = lhs.baseURL?.absoluteString.lowercased() ?? lhs.server.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rhsBase = rhs.baseURL?.absoluteString.lowercased() ?? rhs.server.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lhsBase == rhsBase
                && lhs.username.trimmingCharacters(in: .whitespacesAndNewlines) == rhs.username.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

public struct ChannelGroup: Identifiable, Codable, Hashable, Sendable {
    public let title: String
    public var channels: [Channel]

    public init(title: String, channels: [Channel]) {
        self.title = title
        self.channels = channels
    }

    public var id: String {
        title
    }
}

public struct ChannelGroupSummary: Identifiable, Codable, Hashable, Sendable {
    public let title: String
    public let count: Int

    public init(title: String, count: Int) {
        self.title = title
        self.count = count
    }

    public var id: String {
        title
    }
}

public enum PlaylistSelection: Hashable, Sendable {
    case all
    case favorites
    case favoriteGroups
    case group(String)

    public var displayTitle: String {
        switch self {
        case .all:
            coreLocalized("All Channels")
        case .favorites:
            coreLocalized("Favorite Channels")
        case .favoriteGroups:
            coreLocalized("Favorite Groups")
        case let .group(title):
            title
        }
    }
}

public struct Playlist: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var source: PlaylistSource
    public var sourceID: UUID?
    public var loadedAt: Date
    public var originalURL: URL?
    public private(set) var channels: [Channel]

    // Derived — not encoded
    public private(set) var groups: [ChannelGroup]
    public private(set) var groupSummaries: [ChannelGroupSummary]
    private var channelsByGroup: [String: [Channel]]

    public init(
        id: UUID = UUID(),
        title: String,
        source: PlaylistSource,
        sourceID: UUID? = nil,
        loadedAt: Date = .now,
        originalURL: URL? = nil,
        channels: [Channel]
    ) {
        self.id = id
        self.title = title
        self.source = source
        self.sourceID = sourceID
        self.loadedAt = loadedAt
        self.originalURL = originalURL

        let sorted = channels.sorted { $0.nameLowercased < $1.nameLowercased }
        self.channels = sorted

        let grouped = Dictionary(grouping: sorted) { $0.normalizedGroupTitle }
        channelsByGroup = grouped
        groups = grouped
            .map { ChannelGroup(title: $0.key, channels: $0.value) }
            .sorted { $0.title.lowercased() < $1.title.lowercased() }
        groupSummaries = groups.map { ChannelGroupSummary(title: $0.title, count: $0.channels.count) }
    }

    public func channels(
        in selection: PlaylistSelection,
        searchText: String = "",
        favoriteIDs: Set<UUID> = [],
        favoriteGroupTitles: Set<String> = []
    ) -> [Channel] {
        let baseChannels: [Channel] = switch selection {
        case .all:
            channels
        case .favorites:
            channels.filter { !Task.isCancelled && favoriteIDs.contains($0.id) }
        case .favoriteGroups:
            channels.filter { !Task.isCancelled && favoriteGroupTitles.contains($0.normalizedGroupTitle) }
        case let .group(groupTitle):
            channelsByGroup[groupTitle] ?? []
        }

        let query = searchText.htvSearchQuery
        guard !query.isEmpty else { return baseChannels }

        return baseChannels.filter { !Task.isCancelled && $0.nameLowercased.contains(query) }
    }
}

extension Playlist: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, title, source, sourceID, loadedAt, originalURL, channels
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(UUID.self, forKey: .id),
            title: container.decode(String.self, forKey: .title),
            source: container.decode(PlaylistSource.self, forKey: .source),
            sourceID: container.decodeIfPresent(UUID.self, forKey: .sourceID),
            loadedAt: container.decode(Date.self, forKey: .loadedAt),
            originalURL: container.decodeIfPresent(URL.self, forKey: .originalURL),
            channels: container.decode([Channel].self, forKey: .channels)
        )
    }
}
