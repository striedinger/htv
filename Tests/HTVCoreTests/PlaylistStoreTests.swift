import Foundation
import Testing
@testable import HTVCore
@testable import HTVAppleShared

@Suite("PlaylistStore")
struct PlaylistStoreTests {
    @MainActor
    @Test("addPlaylist loads and stores a new playlist")
    func addPlaylistLoadsAndStores() async throws {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: .demo)

        #expect(store.loadedPlaylists.count == 1)
        #expect(store.selectedPlaylist != nil)
        #expect(store.selectedPlaylist?.title == "Demo Playlist")
    }

    @MainActor
    @Test("multiple playlists can be loaded and switched")
    func multiplePlaylists() async throws {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: .demo)
        guard let firstID = store.selectedPlaylistID else {
            Issue.record("Expected the first playlist to be selected")
            return
        }

        await store.addPlaylist(from: .demo)
        guard let secondID = store.selectedPlaylistID else {
            Issue.record("Expected the second playlist to be selected")
            return
        }

        #expect(store.loadedPlaylists.count == 2)
        #expect(secondID != firstID)

        store.selectPlaylist(firstID)
        #expect(store.selectedPlaylistID == firstID)
    }

    @MainActor
    @Test("removePlaylist removes and selects next")
    func removePlaylist() async throws {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: .demo)
        await store.addPlaylist(from: .demo)
        let firstID = store.loadedPlaylists[0].id

        await store.removePlaylist(id: store.loadedPlaylists[1].id)

        #expect(store.loadedPlaylists.count == 1)
        #expect(store.selectedPlaylistID == firstID)
    }

    @MainActor
    @Test("bootstrap restores cached playlists and favorites")
    func bootstrapRestoresCachedPlaylistsAndFavorites() async throws {
        var sample = Playlist.sample
        sample.sourceID = PlaylistSource.demo.id
        let favoriteID = sample.channels[0].id

        let cache = PlaylistCache(playlists: [sample])
        let prefs = PlaylistPreferences(
            sources: [.demo],
            selectedPlaylistID: sample.id,
            favoriteIDs: [favoriteID],
            favoriteGroupTitles: ["News"],
            lastPlayedPlaylistID: sample.id,
            lastPlayedChannelID: sample.channels[0].id
        )

        let store = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: cache),
            preferencesStore: InMemoryPlaylistPreferencesStore(preferences: prefs)
        )

        await store.restorePreferences()
        await store.restoreCache()

        #expect(store.loadedPlaylists.count == 1)
        #expect(store.selectedPlaylistID == sample.id)
        #expect(store.favoriteIDs == [favoriteID])
        #expect(store.favoriteGroupTitles == ["News"])
        #expect(store.resumableChannel?.id == sample.channels[0].id)
    }

    @MainActor
    @Test("clearAll removes everything")
    func clearAllRemovesEverything() async throws {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: InMemoryPlaylistPreferencesStore()
        )

        await store.addPlaylist(from: .demo)
        #expect(!store.loadedPlaylists.isEmpty)

        await store.clearAll()

        #expect(store.loadedPlaylists.isEmpty)
        #expect(store.selectedPlaylistID == nil)
        #expect(store.favoriteIDs.isEmpty)
        #expect(store.favoriteGroupTitles.isEmpty)
        #expect(store.resumableChannel == nil)
    }

    @Test("playlist builds sorted group summaries with counts")
    func playlistBuildsSortedGroupSummaries() {
        let playlist = Playlist(
            title: "Large Playlist",
            source: .demo,
            channels: [
                Self.channel(name: "Zoo", group: "Beta"),
                Self.channel(name: "Alpha Two", group: "Alpha"),
                Self.channel(name: "Blank", group: "  "),
                Self.channel(name: "Alpha One", group: "Alpha")
            ]
        )

        #expect(playlist.groupSummaries.map(\.title) == ["Alpha", "Beta", "Ungrouped"])
        #expect(playlist.groupSummaries.map(\.count) == [2, 1, 1])
        #expect(playlist.channels(in: .group("Alpha")).map(\.name) == ["Alpha One", "Alpha Two"])
        #expect(
            playlist.channels(in: .favoriteGroups, favoriteGroupTitles: ["Alpha"]).map(\.name) == ["Alpha One", "Alpha Two"]
        )
    }

    @MainActor
    @Test("group favorites are normalized and persisted separately from channel favorites")
    func groupFavoritesPersistSeparately() async throws {
        let preferencesStore = InMemoryPlaylistPreferencesStore()
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: preferencesStore
        )

        await store.toggleFavoriteGroup(title: "  ")
        await store.toggleFavoriteGroup(title: "News")

        #expect(store.favoriteIDs.isEmpty)
        #expect(store.favoriteGroupTitles == ["Ungrouped", "News"])

        let restored = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: preferencesStore
        )

        await restored.restorePreferences()

        #expect(restored.favoriteIDs.isEmpty)
        #expect(restored.favoriteGroupTitles == ["Ungrouped", "News"])
    }

    @MainActor
    @Test("resume channel is available only when the saved channel is loaded in the selected playlist")
    func resumableChannelRequiresLoadedSelectedPlaylist() async throws {
        let firstChannel = Self.channel(name: "One", group: "News")
        let secondChannel = Self.channel(name: "Two", group: "Sports")
        let first = Playlist(title: "First", source: .demo, channels: [firstChannel])
        let second = Playlist(title: "Second", source: .demo, channels: [secondChannel])
        let cache = PlaylistCache(playlists: [first, second])
        let preferencesStore = InMemoryPlaylistPreferencesStore()
        let store = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: cache),
            preferencesStore: preferencesStore
        )

        await store.restoreCache()
        store.selectPlaylist(first.id)
        await store.recordLastPlayed(firstChannel)

        #expect(store.resumableChannel?.id == firstChannel.id)

        store.selectPlaylist(second.id)

        #expect(store.resumableChannel == nil)

        let restored = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: cache),
            preferencesStore: preferencesStore
        )

        await restored.restorePreferences()
        await restored.restoreCache()

        #expect(restored.resumableChannel?.id == firstChannel.id)

        await restored.clearLastPlayed()

        #expect(restored.resumableChannel == nil)

        let cleared = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: cache),
            preferencesStore: preferencesStore
        )

        await cleared.restorePreferences()
        await cleared.restoreCache()

        #expect(cleared.resumableChannel == nil)
    }

    @MainActor
    @Test("selectPlaylist resets channel and group search")
    func selectPlaylistResetsSearchState() async throws {
        let first = Playlist(title: "First", source: .demo, channels: [Self.channel(name: "One", group: "News")])
        let second = Playlist(title: "Second", source: .demo, channels: [Self.channel(name: "Two", group: "Sports")])
        let cache = PlaylistCache(playlists: [first, second])
        let prefs = PlaylistPreferences(sources: [.demo], selectedPlaylistID: first.id, favoriteIDs: [])
        let store = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: cache),
            preferencesStore: InMemoryPlaylistPreferencesStore(preferences: prefs)
        )

        await store.restorePreferences()
        await store.restoreCache()
        store.searchText = "abc"
        store.groupSearchText = "sports"
        store.selection = .group("News")

        store.selectPlaylist(second.id)

        #expect(store.selectedPlaylistID == second.id)
        #expect(store.searchText.isEmpty)
        #expect(store.groupSearchText.isEmpty)
        #expect(store.selection == nil)
        #expect(store.groupSummaries == [ChannelGroupSummary(title: "Sports", count: 1)])
    }

    @MainActor
    @Test("failed persistence rolls back an added playlist")
    func addPlaylistRollsBackAfterPersistenceFailure() async {
        let store = PlaylistStore(
            loader: RemotePlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(),
            preferencesStore: FailingPreferencesStore()
        )

        let succeeded = await store.addPlaylist(from: .demo)

        #expect(!succeeded)
        #expect(store.loadedPlaylists.isEmpty)
        #expect(store.selectedPlaylistID == nil)
    }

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
    @Test("cache restore repairs a stale selected playlist")
    func cacheRestoreRepairsStaleSelection() async {
        let playlist = Playlist.sample
        let prefs = PlaylistPreferences(sources: [.demo], selectedPlaylistID: UUID())
        let store = PlaylistStore(
            loader: FailingPlaylistLoader(),
            cacheStore: InMemoryPlaylistCacheStore(cache: PlaylistCache(playlists: [playlist])),
            preferencesStore: InMemoryPlaylistPreferencesStore(preferences: prefs)
        )

        await store.restorePreferences()
        await store.restoreCache()

        #expect(store.selectedPlaylistID == playlist.id)
    }

    @Test("remote loader parses deterministically without public network access")
    func remoteLoaderParsesLocalResponse() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaylistURLProtocol.self]
        let loader = RemotePlaylistLoader(session: URLSession(configuration: configuration))
        let source = PlaylistSource.remote(Self.url("https://example.com/channels.m3u"))
        let first = try await loader.loadPlaylist(from: source)
        let second = try await loader.loadPlaylist(from: source)

        #expect(first.channels.count == 2)
        #expect(first.channels.map(\.id) == second.channels.map(\.id))
        #expect(first.channels.contains { $0.streamURL.absoluteString.contains("m3u8") })
    }

    @Test("persistent preferences encrypt provider credentials")
    func persistentPreferencesEncryptCredentials() async throws {
        let identifier = UUID().uuidString
        let directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(identifier, isDirectory: true)
        let fileURL = directoryURL.appendingPathComponent("preferences.enc")
        let keyStore = SecureStorageKeyStore(service: "com.hstriedinger.htv.tests", account: identifier)
        let store = EncryptedJSONPlaylistPreferencesStore(fileURL: fileURL, keyStore: keyStore)
        let credentials = XtreamCredentials(server: "https://example.com", username: "private-user", password: "private-password")
        let preferences = PlaylistPreferences(sources: [.xtream(credentials)])

        try await store.save(preferences)

        let encrypted = try Data(contentsOf: fileURL)
        #expect(encrypted.range(of: Data(credentials.username.utf8)) == nil)
        #expect(encrypted.range(of: Data(credentials.password.utf8)) == nil)
        #expect(try await store.loadPreferences() == preferences)

        try await store.clear()
        try await keyStore.clear()
        try FileManager.default.removeItem(at: directoryURL)
    }

    private static func channel(name: String, group: String) -> Channel {
        Channel(
            name: name,
            streamURL: Self.url("https://example.com/\(UUID().uuidString).m3u8"),
            groupTitle: group
        )
    }

    private static func url(_ value: String) -> URL {
        guard let url = URL(string: value) else {
            preconditionFailure("Invalid test URL")
        }
        return url
    }
}

private struct FailingPlaylistLoader: PlaylistLoading {
    func loadPlaylist(from source: PlaylistSource) async throws -> Playlist {
        throw PlaylistLoadingError.invalidSource
    }
}

private actor FailingPreferencesStore: PlaylistPreferencesStoring {
    func loadPreferences() async throws -> PlaylistPreferences? { nil }
    func save(_ preferences: PlaylistPreferences) async throws { throw TestPersistenceError.failed }
    func clear() async throws {}
}

private enum TestPersistenceError: Error {
    case failed
}

private final class PlaylistURLProtocol: URLProtocol, @unchecked Sendable {
    private static let playlist = Data("""
    #EXTM3U
    #EXTINF:-1 tvg-id="news" group-title="News",News One
    https://example.com/news.m3u8
    #EXTINF:-1 tvg-id="sports" group-title="Sports",Sports One
    https://example.com/sports.m3u8
    """.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.playlist)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
