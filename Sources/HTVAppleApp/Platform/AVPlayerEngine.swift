import AVFoundation
import AVKit
import HTVCore
import MediaPlayer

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

        cancelCurrentItemLoading()
        currentChannel = channel
        let asset = AVURLAsset(url: channel.streamURL)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 20
        #if os(iOS) || os(tvOS)
            playerItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        #endif
        #if os(iOS) || os(tvOS)
            playerItem.externalMetadata = metadataItems(for: channel)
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
        cancelCurrentItemLoading()
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentChannel = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func cancelCurrentItemLoading() {
        guard let item = player.currentItem else { return }
        item.cancelPendingSeeks()
        item.asset.cancelLoading()
    }

    private func updateNowPlaying(for channel: Channel) {
        var nowPlayingInfo: [String: Any] = [
            MPMediaItemPropertyTitle: channel.name,
            MPMediaItemPropertyArtist: channel.normalizedGroupTitle,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]

        if let tvgName = channel.tvgName, !tvgName.isEmpty {
            nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = tvgName
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }

    private func metadataItems(for channel: Channel) -> [AVMetadataItem] {
        [
            metadataItem(identifier: .commonIdentifierTitle, value: channel.name),
            metadataItem(identifier: .commonIdentifierDescription, value: channel.normalizedGroupTitle),
            metadataItem(identifier: .iTunesMetadataTrackSubTitle, value: channel.normalizedGroupTitle),
        ]
    }

    private func metadataItem(identifier: AVMetadataIdentifier, value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.extendedLanguageTag = "und"
        return item
    }
}
