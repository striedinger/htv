@testable import HTVAppleShared
@testable import HTVCore
import Testing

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
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[0], channels: channels)

        #expect(viewModel.nextChannel?.name == channels[1].name)
    }

    @MainActor
    @Test("nextChannel returns nil at the last channel")
    func nextChannelAtEnd() {
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[channels.count - 1], channels: channels)

        #expect(viewModel.nextChannel == nil)
    }

    @MainActor
    @Test("previousChannel returns the previous channel in the list")
    func previousChannel() {
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[2], channels: channels)

        #expect(viewModel.previousChannel?.name == channels[1].name)
    }

    @MainActor
    @Test("previousChannel returns nil at the first channel")
    func previousChannelAtStart() {
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[0], channels: channels)

        #expect(viewModel.previousChannel == nil)
    }

    @MainActor
    @Test("playNext advances to the next channel")
    func playNext() {
        let channels = Self.channels
        let engine = StubPlayerEngine()
        let viewModel = makeViewModel(channel: channels[0], channels: channels, engine: engine)

        viewModel.playNext()

        #expect(viewModel.currentChannel == channels[1])
        #expect(engine.playCount == 2)
    }

    @MainActor
    @Test("playNext does nothing at the last channel")
    func playNextAtEnd() {
        let channels = Self.channels
        let engine = StubPlayerEngine()
        let viewModel = makeViewModel(channel: channels[channels.count - 1], channels: channels, engine: engine)

        viewModel.playNext()

        #expect(viewModel.currentChannel == channels[channels.count - 1])
        #expect(engine.playCount == 1)
    }

    @MainActor
    @Test("playPrevious goes to the previous channel")
    func playPrevious() {
        let channels = Self.channels
        let engine = StubPlayerEngine()
        let viewModel = makeViewModel(channel: channels[2], channels: channels, engine: engine)

        viewModel.playPrevious()

        #expect(viewModel.currentChannel == channels[1])
        #expect(engine.playCount == 2)
    }

    @MainActor
    @Test("playPrevious does nothing at the first channel")
    func playPreviousAtStart() {
        let channels = Self.channels
        let engine = StubPlayerEngine()
        let viewModel = makeViewModel(channel: channels[0], channels: channels, engine: engine)

        viewModel.playPrevious()

        #expect(viewModel.currentChannel == channels[0])
        #expect(engine.playCount == 1)
    }

    @MainActor
    @Test("stop clears all state")
    func stop() {
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[0], channels: channels)

        viewModel.stop()

        #expect(viewModel.currentChannel == nil)
        #expect(viewModel.channelList.isEmpty)
        #expect(!viewModel.isPresentingPlayer)
        #expect(viewModel.nextChannel == nil)
        #expect(viewModel.previousChannel == nil)
    }

    @MainActor
    @Test("channelPosition returns correct position string")
    func channelPosition() {
        let channels = Self.channels
        let viewModel = makeViewModel(channel: channels[2], channels: channels)

        #expect(viewModel.channelPosition == "3 / \(channels.count)")
    }

    @MainActor
    private func makeViewModel(
        channel: Channel,
        channels: [Channel],
        engine: StubPlayerEngine = StubPlayerEngine()
    ) -> PlayerViewModel {
        let viewModel = PlayerViewModel(engine: engine)
        viewModel.play(channel, in: channels)
        return viewModel
    }

    @MainActor
    @Test("channel list revision only changes when the playback list changes")
    func channelListRevisionTracksListChanges() {
        let viewModel = PlayerViewModel(engine: StubPlayerEngine())
        viewModel.play(Self.channels[0], in: Self.channels)
        let revision = viewModel.channelListRevision

        viewModel.play(Self.channels[2], in: Self.channels)
        viewModel.playNext()
        #expect(viewModel.channelListRevision == revision)
        #expect(viewModel.currentChannel == Self.channels[3])

        viewModel.play(Self.channels[0], in: Array(Self.channels.prefix(2)))
        #expect(viewModel.channelListRevision != revision)
        #expect(viewModel.hasNext)
    }
}
