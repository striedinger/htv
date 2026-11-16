import Foundation
import Observation

@MainActor
@Observable
public final class PlaylistStore {
    // MARK: - Public state

    public private(set) var loadedPlaylists: [Playlist] = []
    public var selectedPlaylistID: UUID?
    public private(set) var isLoading = false
    public private(set) var warningMessage: String?
    public private(set) var lastErrorDescription: String?
    public var selection: PlaylistSelection?
    public var searchText = ""
    public var groupSearchText = ""
    public var favoriteIDs: Set<UUID>
    public var favoriteGroupTitles: Set<String>
    public private(set) var lastPlayedPlaylistID: UUID?
    public private(set) var lastPlayedChannelID: UUID?

    // MARK: - Private

    public static let stalenessInterval: TimeInterval = 12 * 60 * 60

    private var configuredSources: [PlaylistSource] = []
    private let loader: any PlaylistLoading
    private let cacheStore: any PlaylistCacheStoring
    private let preferencesStore: any PlaylistPreferencesStoring

    public init(
        loader: any PlaylistLoading = RemotePlaylistLoader(),
        cacheStore: any PlaylistCacheStoring = InMemoryPlaylistCacheStore(),
        preferencesStore: any PlaylistPreferencesStoring = InMemoryPlaylistPreferencesStore(),
        favoriteIDs: Set<UUID> = [],
        favoriteGroupTitles: Set<String> = []
    ) {
        self.loader = loader
        self.cacheStore = cacheStore
        self.preferencesStore = preferencesStore
        self.favoriteIDs = favoriteIDs
        self.favoriteGroupTitles = favoriteGroupTitles
    }

    // MARK: - Computed

    public var selectedPlaylist: Playlist? {
        loadedPlaylists.first { $0.id == selectedPlaylistID }
    }

    public var groups: [ChannelGroup] {
        selectedPlaylist?.groups ?? []
    }

    public var groupSummaries: [ChannelGroupSummary] {
        selectedPlaylist?.groupSummaries ?? []
    }

    public var resumableChannel: Channel? {
        guard selectedPlaylistID == lastPlayedPlaylistID,
              let lastPlayedChannelID else { return nil }
        return selectedPlaylist?.channels.first { $0.id == lastPlayedChannelID }
    }

    // MARK: - Bootstrap

    public func bootstrap() async {
        await restorePreferences()
        await restoreCache()

        if loadedPlaylists.isEmpty, configuredSources.isEmpty {
            await addPlaylist(from: .demo)
        } else {
            await refreshStaleSources()
        }
    }

    public func restorePreferences() async {
        do {
            if let prefs = try await preferencesStore.loadPreferences() {
                configuredSources = prefs.sources
                selectedPlaylistID = prefs.selectedPlaylistID
                favoriteIDs = Set(prefs.favoriteIDs)
                favoriteGroupTitles = Set(prefs.favoriteGroupTitles.map(Self.normalizedGroupTitle))
                lastPlayedPlaylistID = prefs.lastPlayedPlaylistID
                lastPlayedChannelID = prefs.lastPlayedChannelID
            }
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    public func restoreCache() async {
        do {
            if let cache = try await cacheStore.loadCache() {
                loadedPlaylists = cache.playlists
                if !loadedPlaylists.contains(where: { $0.id == selectedPlaylistID }) {
                    selectedPlaylistID = loadedPlaylists.first?.id
                }
                let channelIDs = Set(loadedPlaylists.flatMap(\.channels).map(\.id))
                favoriteIDs.formIntersection(channelIDs)
                if let lastPlayedChannelID, !channelIDs.contains(lastPlayedChannelID) {
                    lastPlayedPlaylistID = nil
                    self.lastPlayedChannelID = nil
                }
            }
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Playlist management

    @discardableResult
    public func addPlaylist(from source: PlaylistSource, customName: String? = nil) async -> Bool {
        guard !configuredSources.contains(where: { $0.id == source.id }) else {
            lastErrorDescription = "This playlist has already been added."
            return false
        }

        isLoading = true
        warningMessage = nil
        lastErrorDescription = nil
        defer { isLoading = false }

        var playlist: Playlist
        do {
            playlist = try await loader.loadPlaylist(from: source)
        } catch {
            lastErrorDescription = error.localizedDescription
            return false
        }

        // Snapshot after the network load so edits made while it was in flight are not rolled back.
        let snapshot = snapshot()
        do {
            playlist.id = UUID()
            playlist.sourceID = source.id
            if let name = customName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                playlist.title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            configuredSources.append(source)
            loadedPlaylists.append(playlist)
            selectedPlaylistID = playlist.id
            selection = nil
            try await saveAll()
            return true
        } catch {
            restore(snapshot)
            lastErrorDescription = error.localizedDescription
            try? await saveAll()
            return false
        }
    }

    public func removePlaylist(id: UUID) async {
        let snapshot = snapshot()
        let removedSourceID = loadedPlaylists.first { $0.id == id }?.sourceID
        loadedPlaylists.removeAll { $0.id == id }
        if let removedSourceID {
            configuredSources.removeAll { $0.id == removedSourceID }
        }

        if selectedPlaylistID == id {
            selectedPlaylistID = loadedPlaylists.first?.id
            selection = nil
        }

        do {
            try await saveAll()
        } catch {
            restore(snapshot)
            lastErrorDescription = error.localizedDescription
            try? await saveAll()
        }
    }

    public func selectPlaylist(_ id: UUID) {
        guard loadedPlaylists.contains(where: { $0.id == id }) else { return }
        selectedPlaylistID = id
        selection = nil
        searchText = ""
        groupSearchText = ""
    }

    // MARK: - Refresh

    public func refreshSelected() async {
        guard let playlist = selectedPlaylist,
              let source = configuredSources.first(where: { $0.id == playlist.sourceID })
        else { return }

        isLoading = true
        warningMessage = nil
        lastErrorDescription = nil
        await refreshPlaylist(source: source, existingID: playlist.id)
        isLoading = false
    }

    public func refreshAll() async {
        await refresh(configuredSources)
    }

    /// Refreshes sources whose cached playlist is missing or older than `stalenessInterval`, so long-lived
    /// sessions (especially on Apple TV) pick up provider changes without a manual refresh.
    public func refreshStaleSources(now: Date = .now) async {
        guard !isLoading else { return }
        let staleSources = configuredSources.filter { source in
            guard let playlist = loadedPlaylists.first(where: { $0.sourceID == source.id }) else { return true }
            return now.timeIntervalSince(playlist.loadedAt) > Self.stalenessInterval
        }
        guard !staleSources.isEmpty else { return }
        await refresh(staleSources)
    }

    private func refresh(_ sources: [PlaylistSource]) async {
        isLoading = true
        warningMessage = nil
        lastErrorDescription = nil

        for source in sources {
            let existingID = loadedPlaylists.first { $0.sourceID == source.id }?.id
            await refreshPlaylist(source: source, existingID: existingID)
        }

        isLoading = false
    }

    private func refreshPlaylist(source: PlaylistSource, existingID: UUID?) async {
        var playlist: Playlist
        do {
            playlist = try await loader.loadPlaylist(from: source)
        } catch {
            if existingID != nil {
                warningMessage = "Could not refresh \(source.displayName). Showing cached data."
            }
            lastErrorDescription = error.localizedDescription
            return
        }

        let snapshot = snapshot()
        do {
            playlist.sourceID = source.id
            if let existingID {
                playlist.id = existingID
                if let index = loadedPlaylists.firstIndex(where: { $0.id == existingID }) {
                    playlist.title = loadedPlaylists[index].title
                    migrateChannelReferences(from: loadedPlaylists[index], to: playlist)
                    loadedPlaylists[index] = playlist
                } else {
                    loadedPlaylists.append(playlist)
                }
            } else {
                loadedPlaylists.append(playlist)
            }
            try await saveAll()
        } catch {
            restore(snapshot)
            lastErrorDescription = error.localizedDescription
            try? await saveAll()
        }
    }
}

extension PlaylistStore {
    // MARK: - Favorites

    public func toggleFavorite(_ channel: Channel) async {
        let oldFavoriteIDs = favoriteIDs
        if favoriteIDs.contains(channel.id) {
            favoriteIDs.remove(channel.id)
        } else {
            favoriteIDs.insert(channel.id)
        }

        do {
            try await savePreferences()
        } catch {
            favoriteIDs = oldFavoriteIDs
            lastErrorDescription = error.localizedDescription
        }
    }

    public func isFavorite(_ channel: Channel) -> Bool {
        favoriteIDs.contains(channel.id)
    }

    public func toggleFavoriteGroup(title: String) async {
        let oldFavoriteGroupTitles = favoriteGroupTitles
        let normalizedTitle = Self.normalizedGroupTitle(title)
        if favoriteGroupTitles.contains(normalizedTitle) {
            favoriteGroupTitles.remove(normalizedTitle)
        } else {
            favoriteGroupTitles.insert(normalizedTitle)
        }

        do {
            try await savePreferences()
        } catch {
            favoriteGroupTitles = oldFavoriteGroupTitles
            lastErrorDescription = error.localizedDescription
        }
    }

    public func isFavoriteGroup(title: String) -> Bool {
        favoriteGroupTitles.contains(Self.normalizedGroupTitle(title))
    }

    public func recordLastPlayed(_ channel: Channel) async {
        guard let selectedPlaylistID else { return }
        let oldPlaylistID = lastPlayedPlaylistID
        let oldChannelID = lastPlayedChannelID
        lastPlayedPlaylistID = selectedPlaylistID
        lastPlayedChannelID = channel.id

        do {
            try await savePreferences()
        } catch {
            lastPlayedPlaylistID = oldPlaylistID
            lastPlayedChannelID = oldChannelID
            lastErrorDescription = error.localizedDescription
        }
    }

    public func clearLastPlayed() async {
        let oldPlaylistID = lastPlayedPlaylistID
        let oldChannelID = lastPlayedChannelID
        lastPlayedPlaylistID = nil
        lastPlayedChannelID = nil

        do {
            try await savePreferences()
        } catch {
            lastPlayedPlaylistID = oldPlaylistID
            lastPlayedChannelID = oldChannelID
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Cache

    public func clearAll() async {
        do {
            try await cacheStore.clear()
            try await preferencesStore.clear()
            loadedPlaylists = []
            configuredSources = []
            selectedPlaylistID = nil
            favoriteIDs = []
            favoriteGroupTitles = []
            lastPlayedPlaylistID = nil
            lastPlayedChannelID = nil
            selection = nil
            searchText = ""
            groupSearchText = ""
            warningMessage = nil
            lastErrorDescription = nil
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Persistence

    private func saveAll() async throws {
        try await savePreferences()
        try await saveCache()
    }

    private func saveCache() async throws {
        let cache = PlaylistCache(playlists: loadedPlaylists)
        try await cacheStore.save(cache)
    }

    private func savePreferences() async throws {
        let prefs = PlaylistPreferences(
            sources: configuredSources,
            selectedPlaylistID: selectedPlaylistID,
            favoriteIDs: Array(favoriteIDs).sorted { $0.uuidString < $1.uuidString },
            favoriteGroupTitles: favoriteGroupTitles.sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            },
            lastPlayedPlaylistID: lastPlayedPlaylistID,
            lastPlayedChannelID: lastPlayedChannelID
        )
        try await preferencesStore.save(prefs)
    }

    private static func normalizedGroupTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Ungrouped" : trimmed
    }

    private func migrateChannelReferences(from oldPlaylist: Playlist, to newPlaylist: Playlist) {
        let newChannelsByIdentity = Dictionary(newPlaylist.channels.map { (Self.channelIdentity($0), $0) }, uniquingKeysWith: { first, _ in first })

        for oldChannel in oldPlaylist.channels where favoriteIDs.remove(oldChannel.id) != nil {
            if let newChannel = newChannelsByIdentity[Self.channelIdentity(oldChannel)] {
                favoriteIDs.insert(newChannel.id)
            }
        }

        if lastPlayedPlaylistID == oldPlaylist.id,
           let lastPlayedChannelID,
           let oldChannel = oldPlaylist.channels.first(where: { $0.id == lastPlayedChannelID })
        {
            self.lastPlayedChannelID = newChannelsByIdentity[Self.channelIdentity(oldChannel)]?.id
            if self.lastPlayedChannelID == nil {
                lastPlayedPlaylistID = nil
            }
        }
    }

    private static func channelIdentity(_ channel: Channel) -> String {
        let tvgID = channel.tvgID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return tvgID.isEmpty ? channel.streamURL.absoluteString : "tvg-id:\(tvgID)"
    }

    private func snapshot() -> StoreSnapshot {
        StoreSnapshot(
            loadedPlaylists: loadedPlaylists,
            configuredSources: configuredSources,
            selectedPlaylistID: selectedPlaylistID,
            selection: selection,
            favoriteIDs: favoriteIDs,
            favoriteGroupTitles: favoriteGroupTitles,
            lastPlayedPlaylistID: lastPlayedPlaylistID,
            lastPlayedChannelID: lastPlayedChannelID
        )
    }

    private func restore(_ snapshot: StoreSnapshot) {
        loadedPlaylists = snapshot.loadedPlaylists
        configuredSources = snapshot.configuredSources
        selectedPlaylistID = snapshot.selectedPlaylistID
        selection = snapshot.selection
        favoriteIDs = snapshot.favoriteIDs
        favoriteGroupTitles = snapshot.favoriteGroupTitles
        lastPlayedPlaylistID = snapshot.lastPlayedPlaylistID
        lastPlayedChannelID = snapshot.lastPlayedChannelID
    }
}

private struct StoreSnapshot {
    let loadedPlaylists: [Playlist]
    let configuredSources: [PlaylistSource]
    let selectedPlaylistID: UUID?
    let selection: PlaylistSelection?
    let favoriteIDs: Set<UUID>
    let favoriteGroupTitles: Set<String>
    let lastPlayedPlaylistID: UUID?
    let lastPlayedChannelID: UUID?
}
