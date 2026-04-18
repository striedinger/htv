import AVKit
import AVFoundation
import MediaPlayer
import HTVCore

@MainActor
public final class AVPlayerEngine: PlayerEngine {
    public let kind: PlayerEngineKind = .avPlayer
    public let player: AVPlayer
    public private(set) var currentChannel: Channel?

    public init(player: AVPlayer = AVPlayer()) {
        self.player = player
        player.isMuted = false
        player.volume = 1.0
    }

    public func play(channel: Channel) {
        #if os(iOS) || os(tvOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif

        currentChannel = channel
        let playerItem = AVPlayerItem(url: channel.streamURL)
        playerItem.preferredForwardBufferDuration = 20
        #if os(iOS) || os(tvOS)
        playerItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        #endif
        #if os(iOS) || os(tvOS)
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = channel.name as NSString
        title.extendedLanguageTag = "und"
        playerItem.externalMetadata = [title]
        #endif
        player.replaceCurrentItem(with: playerItem)
        player.automaticallyWaitsToMinimizeStalling = true
        player.audiovisualBackgroundPlaybackPolicy = .automatic
        player.allowsExternalPlayback = true
        player.isMuted = false
        player.play()
        updateNowPlaying(for: channel)
    }

    public func play() {
        player.play()
    }

    public func pause() {
        player.pause()
    }

    public func togglePlayback() {
        if player.timeControlStatus == .paused {
            play()
        } else {
            pause()
        }
    }

    public func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentChannel = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func updateNowPlaying(for channel: Channel) {
        var nowPlayingInfo: [String: Any] = [
            MPMediaItemPropertyTitle: channel.name,
            MPMediaItemPropertyArtist: channel.normalizedGroupTitle,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]

        if let tvgName = channel.tvgName, !tvgName.isEmpty {
            nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = tvgName
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }
}
