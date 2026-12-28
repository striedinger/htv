import AVFoundation
import AVKit
import CoreMedia
import HTVCore
import MediaPlayer

@MainActor
public final class AVPlayerEngine: PlayerEngine {
    public let kind: PlayerEngineKind = .avPlayer
    public let player: AVPlayer
    public private(set) var currentChannel: Channel?

    #if os(iOS) || os(tvOS)
        private var interruptionObserver: NSObjectProtocol?
        private var routeChangeObserver: NSObjectProtocol?
    #endif

    public init(player: AVPlayer = AVPlayer()) {
        self.player = player
        player.isMuted = false
        player.volume = 1.0
        setupAudioSessionObservers()
    }

    public func play(channel: Channel) {
        #if os(iOS) || os(tvOS)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
        #endif

        cancelCurrentItemLoading()
        currentChannel = channel

        var options: [String: Any] = [:]
        if !channel.httpHeaders.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = channel.httpHeaders
        }
        let asset = AVURLAsset(url: channel.streamURL, options: options.isEmpty ? nil : options)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 20
        #if os(iOS) || os(tvOS)
            playerItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
            playerItem.externalMetadata = metadataItems(for: channel)
        #endif
        player.replaceCurrentItem(with: playerItem)
        player.automaticallyWaitsToMinimizeStalling = true
        player.audiovisualBackgroundPlaybackPolicy = .automatic
        player.allowsExternalPlayback = true
        player.isMuted = false
        player.play()
        updateNowPlaying(for: channel, isLive: true)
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

    public func seekToLive() {
        guard let item = player.currentItem,
              let seekableRange = item.seekableTimeRanges.last?.timeRangeValue else { return }
        let livePosition = CMTimeAdd(seekableRange.start, seekableRange.duration)
        let offset = CMTime(seconds: 2, preferredTimescale: 600)
        let target = CMTimeCompare(seekableRange.duration, offset) > 0 ? CMTimeSubtract(livePosition, offset) : livePosition
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    public func stop() {
        cancelCurrentItemLoading()
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentChannel = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(iOS) || os(tvOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    public func updateNowPlayingLiveStatus(for item: AVPlayerItem) {
        guard let channel = currentChannel else { return }
        let isLive = item.duration.isIndefinite || !item.duration.isNumeric
        updateNowPlaying(for: channel, isLive: isLive)
    }

    private func setupAudioSessionObservers() {
        #if os(iOS) || os(tvOS)
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                Task { @MainActor [weak self] in
                    self?.handleAudioInterruption(typeValue: typeValue, optionsValue: optionsValue)
                }
            }

            routeChangeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                Task { @MainActor [weak self] in
                    self?.handleRouteChange(reasonValue: reasonValue)
                }
            }
        #endif
    }

    #if os(iOS) || os(tvOS)
        private func handleAudioInterruption(typeValue: UInt?, optionsValue: UInt?) {
            guard currentChannel != nil,
                  let typeValue,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

            switch type {
            case .began:
                player.pause()
            case .ended:
                if let optionsValue,
                   AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume)
                {
                    player.play()
                }
            @unknown default:
                break
            }
        }

        private func handleRouteChange(reasonValue: UInt?) {
            guard currentChannel != nil,
                  let reasonValue,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }

            if reason == .oldDeviceUnavailable {
                player.pause()
            }
        }
    #endif

    private func cancelCurrentItemLoading() {
        guard let item = player.currentItem else { return }
        item.cancelPendingSeeks()
        item.asset.cancelLoading()
    }

    private func updateNowPlaying(for channel: Channel, isLive: Bool) {
        var nowPlayingInfo: [String: Any] = [
            MPMediaItemPropertyTitle: channel.name,
            MPMediaItemPropertyArtist: channel.normalizedGroupTitle,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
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
