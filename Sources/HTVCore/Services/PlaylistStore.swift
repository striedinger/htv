import Foundation
import Observation

@MainActor
@Observable
public final class PlaylistStore {
    public internal(set) var loadedPlaylists: [Playlist] = []
    public var selectedPlaylistID: UUID?
    public internal(set) var warningMessage: String?
    public internal(set) var lastErrorDescription: String?
    public var selection: PlaylistSelection?
    public var searchText = ""
    public var groupSearchText = ""
    public var favoriteIDs: Set<UUID>
    public var globalFavoriteGroupTitles: Set<String>
    public internal(set) var favoriteGroupsBySource: [UUID: Set<String>] = [:]
    public internal(set) var lastPlayedPlaylistID: UUID?
    public internal(set) var lastPlayedChannelID: UUID?
    public internal(set) var recentChannelIDs: [UUID] = []

    public static let stalenessInterval: TimeInterval = 12 * 60 * 60
    public static let maxRecentChannels = 8

    var activeOperations = 0
    var configuredSources: [PlaylistSource] = []
    let loader: any PlaylistLoading
    let cacheStore: any PlaylistCacheStoring
    let preferencesStore: any PlaylistPreferencesStoring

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
        globalFavoriteGroupTitles = Set(favoriteGroupTitles.map(Self.normalizedGroupTitle))
    }

    public var isLoading: Bool {
        activeOperations > 0
    }

    public var selectedPlaylist: Playlist? {
        loadedPlaylists.first { $0.id == selectedPlaylistID }
    }

    public var favoriteGroupTitles: Set<String> {
        get {
            guard let sourceID = selectedPlaylist?.sourceID else {
                return globalFavoriteGroupTitles
            }
            return favoriteGroupsBySource[sourceID] ?? globalFavoriteGroupTitles
        }
        set {
            let normalized = Set(newValue.map(Self.normalizedGroupTitle))
            if let sourceID = selectedPlaylist?.sourceID {
                favoriteGroupsBySource[sourceID] = normalized
            } else {
                globalFavoriteGroupTitles = normalized
            }
        }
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

    public var recentChannels: [Channel] {
        guard let playlist = selectedPlaylist, !recentChannelIDs.isEmpty else { return [] }
        let byID = Dictionary(playlist.channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recentChannelIDs.compactMap { byID[$0] }
    }

    public func source(for playlistID: UUID) -> PlaylistSource? {
        guard let sourceID = loadedPlaylists.first(where: { $0.id == playlistID })?.sourceID else { return nil }
        return configuredSources.first { $0.id == sourceID }
    }

    public func dismissWarning() {
        warningMessage = nil
    }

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
                globalFavoriteGroupTitles = Set(prefs.favoriteGroupTitles.map(Self.normalizedGroupTitle))
                favoriteGroupsBySource = prefs.favoriteGroupsBySource.mapValues { Set($0.map(Self.normalizedGroupTitle)) }
                lastPlayedPlaylistID = prefs.lastPlayedPlaylistID
                lastPlayedChannelID = prefs.lastPlayedChannelID
                recentChannelIDs = prefs.recentChannelIDs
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
                recentChannelIDs.removeAll { !channelIDs.contains($0) }
                if let lastPlayedChannelID, !channelIDs.contains(lastPlayedChannelID) {
                    lastPlayedPlaylistID = nil
                    self.lastPlayedChannelID = nil
                }
            }
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    @discardableResult
    public func addPlaylist(from source: PlaylistSource, customName: String? = nil) async -> Bool {
        guard !configuredSources.contains(where: { $0.matches(source) }) else {
            lastErrorDescription = coreLocalized("This playlist has already been added.")
            return false
        }

        activeOperations += 1
        warningMessage = nil
        lastErrorDescription = nil
        defer { activeOperations -= 1 }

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

    @discardableResult
    public func renamePlaylist(id: UUID, title: String) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = loadedPlaylists.firstIndex(where: { $0.id == id }) else { return false }

        let snapshot = snapshot()
        loadedPlaylists[index].title = trimmed
        do {
            try await saveCache()
            return true
        } catch {
            restore(snapshot)
            lastErrorDescription = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func updatePlaylistSource(id: UUID, source updatedSource: PlaylistSource, customName: String? = nil) async -> Bool {
        guard let playlistIndex = loadedPlaylists.firstIndex(where: { $0.id == id }) else { return false }
        let existingSourceID = loadedPlaylists[playlistIndex].sourceID

        var sourceToLoad = updatedSource
        if let existingSourceID {
            sourceToLoad.id = existingSourceID
        }

        guard !configuredSources.contains(where: { $0.id != sourceToLoad.id && $0.matches(sourceToLoad) }) else {
            lastErrorDescription = coreLocalized("Another playlist already uses this source.")
            return false
        }

        activeOperations += 1
        warningMessage = nil
        lastErrorDescription = nil
        defer { activeOperations -= 1 }

        var refreshed: Playlist
        do {
            refreshed = try await loader.loadPlaylist(from: sourceToLoad)
        } catch {
            lastErrorDescription = error.localizedDescription
            return false
        }

        let snapshot = snapshot()
        do {
            let oldPlaylist = loadedPlaylists[playlistIndex]
            refreshed.id = oldPlaylist.id
            refreshed.sourceID = sourceToLoad.id
            let trimmedName = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            refreshed.title = trimmedName.isEmpty ? oldPlaylist.title : trimmedName

            if let sourceIndex = configuredSources.firstIndex(where: { $0.id == sourceToLoad.id }) {
                configuredSources[sourceIndex] = sourceToLoad
            } else {
                configuredSources.append(sourceToLoad)
            }

            migrateChannelReferences(from: oldPlaylist, to: refreshed)
            loadedPlaylists[playlistIndex] = refreshed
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
            favoriteGroupsBySource.removeValue(forKey: removedSourceID)
        }

        if selectedPlaylistID == id {
            selectedPlaylistID = loadedPlaylists.first?.id
            selection = nil
        }

        let remainingChannelIDs = Set(loadedPlaylists.flatMap(\.channels).map(\.id))
        favoriteIDs.formIntersection(remainingChannelIDs)
        recentChannelIDs.removeAll { !remainingChannelIDs.contains($0) }
        if lastPlayedPlaylistID == id {
            lastPlayedPlaylistID = nil
            lastPlayedChannelID = nil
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
        Task {
            try? await savePreferences()
        }
    }
}
