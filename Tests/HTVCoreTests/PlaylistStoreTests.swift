import Foundation
import Testing
@testable import HTVCore
@testable import HTVAppleShared

@Suite("PlaylistStore")
struct PlaylistStoreTests {
    private static let publicCanadaPlaylistURL = URL(string: "https://iptv-org.github.io/iptv/countries/ca.m3u")!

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
        let firstID = store.selectedPlaylistID!

        await store.addPlaylist(from: .demo)
        let secondID = store.selectedPlaylistID!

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
        let favoriteID = UUID()
        var sample = Playlist.sample
        sample.sourceID = PlaylistSource.demo.id

        let cache = PlaylistCache(playlists: [sample])
        let prefs = PlaylistPreferences(
            sources: [.demo],
            selectedPlaylistID: sample.id,
            favoriteIDs: [favoriteID]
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
    }

    @Test("remote loader parses public IPTV playlist")
    func remoteLoaderParsesPublicPlaylist() async throws {
        let loader = RemotePlaylistLoader()
        let playlist = try await loader.loadPlaylist(from: .remote(Self.publicCanadaPlaylistURL))

        #expect(!playlist.channels.isEmpty)
        #expect(playlist.source.value == Self.publicCanadaPlaylistURL.absoluteString)
        #expect(playlist.channels.contains { $0.streamURL.absoluteString.contains("m3u8") })
    }
}

private struct FailingPlaylistLoader: PlaylistLoading {
    func loadPlaylist(from source: PlaylistSource) async throws -> Playlist {
        throw PlaylistLoadingError.invalidSource
    }
}

// MARK: - PlayerViewModel Tests

@MainActor
private final class StubPlayerEngine: PlayerEngine {
    let kind: PlayerEngineKind = .avPlayer
    private(set) var currentChannel: Channel?
    private(set) var playCount = 0
    private(set) var resumeCount = 0
    private(set) var pauseCount = 0
    private(set) var toggleCount = 0
    private(set) var stopCount = 0

    func play(channel: Channel) {
        currentChannel = channel
        playCount += 1
    }

    func play() {
        resumeCount += 1
    }

    func pause() {
        pauseCount += 1
    }

    func togglePlayback() {
        toggleCount += 1
    }

    func stop() {
        currentChannel = nil
        stopCount += 1
    }
}

@Suite("PlayerViewModel")
struct PlayerViewModelTests {
    private static let channels = Playlist.sample.channels

    @MainActor
    @Test("nextChannel returns the next channel in the list")
    func nextChannel() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[0], in: ch)

        #expect(vm.nextChannel?.name == ch[1].name)
    }

    @MainActor
    @Test("nextChannel returns nil at the last channel")
    func nextChannelAtEnd() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[ch.count - 1], in: ch)

        #expect(vm.nextChannel == nil)
    }

    @MainActor
    @Test("previousChannel returns the previous channel in the list")
    func previousChannel() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[2], in: ch)

        #expect(vm.previousChannel?.name == ch[1].name)
    }

    @MainActor
    @Test("previousChannel returns nil at the first channel")
    func previousChannelAtStart() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[0], in: ch)

        #expect(vm.previousChannel == nil)
    }

    @MainActor
    @Test("playNext advances to the next channel")
    func playNext() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[0], in: ch)

        vm.playNext()

        #expect(vm.currentChannel == ch[1])
        #expect(engine.playCount == 2)
    }

    @MainActor
    @Test("playNext does nothing at the last channel")
    func playNextAtEnd() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[ch.count - 1], in: ch)

        vm.playNext()

        #expect(vm.currentChannel == ch[ch.count - 1])
        #expect(engine.playCount == 1)
    }

    @MainActor
    @Test("playPrevious goes to the previous channel")
    func playPrevious() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[2], in: ch)

        vm.playPrevious()

        #expect(vm.currentChannel == ch[1])
        #expect(engine.playCount == 2)
    }

    @MainActor
    @Test("playPrevious does nothing at the first channel")
    func playPreviousAtStart() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[0], in: ch)

        vm.playPrevious()

        #expect(vm.currentChannel == ch[0])
        #expect(engine.playCount == 1)
    }

    @MainActor
    @Test("stop clears all state")
    func stop() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[0], in: ch)

        vm.stop()

        #expect(vm.currentChannel == nil)
        #expect(vm.channelList.isEmpty)
        #expect(!vm.isPresentingPlayer)
        #expect(vm.nextChannel == nil)
        #expect(vm.previousChannel == nil)
    }

    @MainActor
    @Test("channelPosition returns correct position string")
    func channelPosition() {
        let ch = Self.channels
        let engine = StubPlayerEngine()
        let vm = PlayerViewModel(engine: engine)
        vm.play(ch[2], in: ch)

        #expect(vm.channelPosition == "3 / \(ch.count)")
    }
}
