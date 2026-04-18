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
    public var favoriteIDs: Set<UUID>

    // MARK: - Private

    private var configuredSources: [PlaylistSource] = []
    private let loader: any PlaylistLoading
    private let cacheStore: any PlaylistCacheStoring
    private let preferencesStore: any PlaylistPreferencesStoring

    public init(
        loader: any PlaylistLoading = RemotePlaylistLoader(),
        cacheStore: any PlaylistCacheStoring = InMemoryPlaylistCacheStore(),
        preferencesStore: any PlaylistPreferencesStoring = InMemoryPlaylistPreferencesStore(),
        favoriteIDs: Set<UUID> = []
    ) {
        self.loader = loader
        self.cacheStore = cacheStore
        self.preferencesStore = preferencesStore
        self.favoriteIDs = favoriteIDs
    }

    // MARK: - Computed

    public var selectedPlaylist: Playlist? {
        loadedPlaylists.first { $0.id == selectedPlaylistID }
    }

    public var groups: [ChannelGroup] {
        selectedPlaylist?.groups ?? []
    }

    // MARK: - Bootstrap

    public func bootstrap() async {
        await restorePreferences()
        await restoreCache()

        if loadedPlaylists.isEmpty, configuredSources.isEmpty {
            await addPlaylist(from: .demo)
        } else if loadedPlaylists.isEmpty {
            await refreshAll()
        }
    }

    public func restorePreferences() async {
        do {
            if let prefs = try await preferencesStore.loadPreferences() {
                configuredSources = prefs.sources
                selectedPlaylistID = prefs.selectedPlaylistID
                favoriteIDs = Set(prefs.favoriteIDs)
            }
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    public func restoreCache() async {
        do {
            if let cache = try await cacheStore.loadCache() {
                loadedPlaylists = cache.playlists
                if selectedPlaylistID == nil, let first = loadedPlaylists.first {
                    selectedPlaylistID = first.id
                }
            }
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Playlist management

    @discardableResult
    public func addPlaylist(from source: PlaylistSource, customName: String? = nil) async -> Bool {
        configuredSources.append(source)
        isLoading = true
        warningMessage = nil
        lastErrorDescription = nil

        do {
            var playlist = try await loader.loadPlaylist(from: source)
            playlist.id = UUID()
            playlist.sourceID = source.id
            if let name = customName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                playlist.title = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            loadedPlaylists.append(playlist)
            selectedPlaylistID = playlist.id
            selection = nil
            try await saveAll()
            isLoading = false
            return true
        } catch {
            lastErrorDescription = error.localizedDescription
            configuredSources.removeAll { $0.id == source.id }
            isLoading = false
            return false
        }
    }

    public func removePlaylist(id: UUID) async {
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
            lastErrorDescription = error.localizedDescription
        }
    }

    public func selectPlaylist(_ id: UUID) {
        selectedPlaylistID = id
        selection = nil
        searchText = ""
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
        isLoading = true
        warningMessage = nil
        lastErrorDescription = nil

        for source in configuredSources {
            let existingID = loadedPlaylists.first { $0.sourceID == source.id }?.id
            await refreshPlaylist(source: source, existingID: existingID)
        }

        isLoading = false
    }

    private func refreshPlaylist(source: PlaylistSource, existingID: UUID?) async {
        do {
            var playlist = try await loader.loadPlaylist(from: source)
            playlist.sourceID = source.id
            if let existingID {
                playlist.id = existingID
                if let index = loadedPlaylists.firstIndex(where: { $0.id == existingID }) {
                    loadedPlaylists[index] = playlist
                } else {
                    loadedPlaylists.append(playlist)
                }
            } else {
                loadedPlaylists.append(playlist)
            }
            try await saveAll()
        } catch {
            if existingID != nil {
                warningMessage = "Could not refresh \(source.displayName). Showing cached data."
            }
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Favorites

    public func toggleFavorite(_ channel: Channel) async {
        if favoriteIDs.contains(channel.id) {
            favoriteIDs.remove(channel.id)
        } else {
            favoriteIDs.insert(channel.id)
        }

        do {
            try await savePreferences()
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    public func isFavorite(_ channel: Channel) -> Bool {
        favoriteIDs.contains(channel.id)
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
            warningMessage = nil
            lastErrorDescription = nil
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    // MARK: - Persistence

    private func saveAll() async throws {
        try await saveCache()
        try await savePreferences()
    }

    private func saveCache() async throws {
        let cache = PlaylistCache(playlists: loadedPlaylists)
        try await cacheStore.save(cache)
    }

    private func savePreferences() async throws {
        let prefs = PlaylistPreferences(
            sources: configuredSources,
            selectedPlaylistID: selectedPlaylistID,
            favoriteIDs: Array(favoriteIDs).sorted { $0.uuidString < $1.uuidString }
        )
        try await preferencesStore.save(prefs)
    }
}
