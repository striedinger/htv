import Foundation
@testable import HTVCore
import Testing

@Suite("PlaylistStore refresh")
struct PlaylistStoreRefreshTests {
    @MainActor
    @Test("refresh preserves custom title, favorites, and last played channel")
    func refreshPreservesPlaylistReferences() async {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: .demo, customName: "Living Room")
        guard let channel = store.selectedPlaylist?.channels.first else {
            Issue.record("Expected the demo playlist to contain a channel")
            return
        }
        await store.toggleFavorite(channel)
        await store.recordLastPlayed(channel)

        await store.refreshSelected()

        #expect(store.selectedPlaylist?.title == "Living Room")
        #expect(store.selectedPlaylist?.channels.contains(where: { store.favoriteIDs.contains($0.id) }) == true)
        #expect(store.resumableChannel != nil)
    }

    @MainActor
    @Test("bootstrap refreshes only playlists older than the staleness interval", arguments: [false, true])
    func bootstrapRefreshesStalePlaylists(isStale: Bool) async {
        let age = PlaylistStore.stalenessInterval + (isStale ? 60 : -60)
        let cached = Playlist(
            title: "Cached",
            source: .demo,
            sourceID: PlaylistSource.demo.id,
            loadedAt: .now.addingTimeInterval(-age),
            channels: Playlist.sample.channels
        )
        let loader = CountingPlaylistLoader()
        let store = PlaylistStore(
            loader: loader,
            cacheStore: InMemoryPlaylistCacheStore(cache: PlaylistCache(playlists: [cached])),
            preferencesStore: InMemoryPlaylistPreferencesStore(preferences: PlaylistPreferences(sources: [.demo]))
        )

        await store.bootstrap()

        #expect(await loader.loadCount == (isStale ? 1 : 0))
        #expect(store.loadedPlaylists.count == 1)
        #expect(store.selectedPlaylist?.title == "Cached")
        #expect(store.isLoading == false)
    }

    @MainActor
    @Test("failed refresh keeps cached data and does not roll back in-flight UI state")
    func failedRefreshKeepsUserState() async {
        var sample = Playlist.sample
        sample.sourceID = PlaylistSource.demo.id
        let store = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: PlaylistCache(playlists: [sample])),
            preferencesStore: InMemoryPlaylistPreferencesStore(preferences: PlaylistPreferences(sources: [.demo]))
        )
        await store.restorePreferences()
        await store.restoreCache()

        store.searchText = "news"
        await store.refreshSelected()

        #expect(store.searchText == "news")
        #expect(store.loadedPlaylists.count == 1)
        #expect(store.warningMessage != nil)
    }
}

private actor CountingPlaylistLoader: PlaylistLoading {
    private(set) var loadCount = 0

    func loadPlaylist(from source: PlaylistSource) async throws -> Playlist {
        loadCount += 1
        return try await RemotePlaylistLoader().loadPlaylist(from: source)
    }
}
