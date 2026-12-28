import Foundation
@testable import HTVAppleShared
@testable import HTVCore
import Testing

@Suite("PlaylistStore Extended & Cache")
struct PlaylistStoreExtendedTests {
    @MainActor
    @Test("semantic duplicate remote and xtream sources are rejected")
    func semanticDuplicateSourcesAreRejected() async {
        let store = PlaylistStore(
            loader: StubPastedLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )
        guard let url = URL(string: "https://example.com/list.m3u") else {
            Issue.record("Invalid test URL")
            return
        }

        #expect(await store.addPlaylist(from: .remote(url)))
        #expect(await !store.addPlaylist(from: .remote(url)))
        #expect(store.loadedPlaylists.count == 1)

        let creds = XtreamCredentials(server: "http://tv.example.com:8080/", username: "alice", password: "old")
        let sameCreds = XtreamCredentials(server: "http://tv.example.com:8080", username: "alice", password: "new")
        #expect(await store.addPlaylist(from: .xtream(creds)))
        #expect(await !store.addPlaylist(from: .xtream(sameCreds)))
        #expect(store.loadedPlaylists.count == 2)
    }

    @MainActor
    @Test("renamePlaylist and updatePlaylistSource preserve playlist ID and favorites")
    func renameAndUpdatePlaylist() async {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        let m3u = """
        #EXTM3U
        #EXTINF:-1 tvg-id="news" group-title="News",News HD
        https://example.com/news-hd.m3u8
        #EXTINF:-1 tvg-id="news" group-title="News",News SD
        https://example.com/news-sd.m3u8
        """
        #expect(await store.addPlaylist(from: .pasted(m3u), customName: "Initial"))
        guard let playlist = store.selectedPlaylist else {
            Issue.record("Expected playlist")
            return
        }

        for channel in playlist.channels {
            await store.toggleFavorite(channel)
        }
        #expect(store.favoriteIDs.count == 2)

        #expect(await store.renamePlaylist(id: playlist.id, title: "Living Room"))
        #expect(store.selectedPlaylist?.title == "Living Room")

        await store.refreshSelected()
        #expect(store.favoriteIDs.count == 2)

        #expect(await store.updatePlaylistSource(id: playlist.id, source: .pasted(m3u), customName: "Updated"))
        #expect(store.selectedPlaylist?.id == playlist.id)
        #expect(store.selectedPlaylist?.title == "Updated")
        #expect(store.favoriteIDs.count == 2)
    }

    @MainActor
    @Test("recentChannels tracks most recent unique channels up to limit")
    func recentChannelsTracksHistory() async {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )
        await store.addPlaylist(from: .demo)
        guard let channels = store.selectedPlaylist?.channels, channels.count >= 3 else {
            Issue.record("Expected demo channels")
            return
        }

        await store.recordLastPlayed(channels[0])
        await store.recordLastPlayed(channels[1])
        await store.recordLastPlayed(channels[0])

        #expect(store.recentChannels.map(\.id) == [channels[0].id, channels[1].id])
        #expect(store.resumableChannel?.id == channels[0].id)
    }

    @MainActor
    @Test("favorite groups are scoped per playlist source")
    func favoriteGroupsScopedPerSource() async {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: PlaylistSource(kind: .demo))
        guard let firstID = store.selectedPlaylistID else { return }
        await store.toggleFavoriteGroup(title: "News")
        #expect(store.isFavoriteGroup(title: "News"))

        await store.addPlaylist(from: PlaylistSource(kind: .demo))
        #expect(!store.isFavoriteGroup(title: "News"))

        store.selectPlaylist(firstID)
        #expect(store.isFavoriteGroup(title: "News"))
    }

    @Test("per-playlist encrypted cache round-trips, cleans removed playlists, and rejects corruption")
    func encryptedCacheRoundTrip() async throws {
        let identifier = UUID().uuidString
        let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(identifier, isDirectory: true)
        let fileURL = directoryURL.appendingPathComponent("playlist-cache.enc")
        let keyStore = SecureStorageKeyStore(service: "com.hstriedinger.htv.tests", account: identifier)
        let cacheStore = EncryptedJSONPlaylistCacheStore(fileURL: fileURL, keyStore: keyStore)

        let first = Playlist(title: "First", source: .demo, channels: Playlist.sample.channels)
        let second = Playlist(title: "Second", source: .demo, channels: Array(Playlist.sample.channels.prefix(2)))
        try await cacheStore.save(PlaylistCache(playlists: [first, second]))

        let loaded = try await cacheStore.loadCache()
        #expect(loaded?.playlists.map(\.id) == [first.id, second.id])

        try await cacheStore.save(PlaylistCache(playlists: [first]))
        let updated = try await cacheStore.loadCache()
        #expect(updated?.playlists.map(\.id) == [first.id])

        try Data("corrupted".utf8).write(to: fileURL)
        await #expect(throws: (any Error).self) {
            _ = try await cacheStore.loadCache()
        }

        try await cacheStore.clear()
        try await keyStore.clear()
        try FileManager.default.removeItem(at: directoryURL)
    }

    @Test("htvSearchQuery strips zero-width and control characters")
    func searchQueryStripsInvisibleCharacters() {
        #expect(" \u{FEFF}BBC\u{200B} News\n ".htvSearchQuery == "bbc news")
    }
}

private struct StubPastedLoader: PlaylistLoading {
    func loadPlaylist(from source: PlaylistSource) async throws -> Playlist {
        Playlist(
            title: source.displayName,
            source: source,
            sourceID: source.id,
            channels: Playlist.sample.channels
        )
    }
}
