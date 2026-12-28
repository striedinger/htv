import AVFoundation
import CoreMedia
import Foundation
import HTVCore
import Observation
import os

@MainActor
@Observable
public final class PlayerViewModel {
    public private(set) var currentChannel: Channel?
    public private(set) var isPresentingPlayer = false
    public private(set) var channelList: [Channel] = [] {
        didSet { channelListRevision &+= 1 }
    }

    public private(set) var channelListRevision = 0
    private var currentIndex: Int?
    public var errorMessage: String?
    public var isRetryAvailable = false
    public var onChannelPlayed: ((Channel) -> Void)?

    static let maxRecoveryAttempts = 3
    static let logger = Logger(subsystem: "com.hstriedinger.htv", category: "Playback")

    let engine: any PlayerEngine
    private var itemStatusObservation: NSKeyValueObservation?
    private var playerTimeControlObservation: NSKeyValueObservation?
    private var failedObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var errorLogObserver: NSObjectProtocol?
    private var stallTask: Task<Void, Never>?
    var waitingRecoveryTask: Task<Void, Never>?
    var recoveryTask: Task<Void, Never>?
    var stablePlaybackTask: Task<Void, Never>?
    var httpProbeTask: Task<Void, Never>?
    var pendingRecoveryPriority: RecoveryPriority?
    var shouldSeekToLiveOnReady = false
    var recoveryAttempts = 0
    var isUserPaused = false

    public init(engine: any PlayerEngine = AVPlayerEngine()) {
        self.engine = engine
    }

    func observePlayback() {
        cleanupObservers()

        guard let player = avPlayerEngine?.player,
              let item = player.currentItem else { return }

        playerTimeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                self?.handleTimeControlChange(player: player, item: item)
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                self?.handleItemStatusChange(item)
            }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let fallback = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Playback failed"
            Task { @MainActor [weak self] in
                self?.handleItemFailure(item, fallback: fallback)
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleStall(item)
            }
        }

        errorLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewErrorLogEntry,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleNewErrorLogEntry(item, player: player)
            }
        }

        stallTask = Task { [weak self, weak player, weak item] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let item, self?.avPlayerEngine?.player.currentItem === item else { return }
            if item.status != .readyToPlay {
                let reason = player?.reasonForWaitingToPlay.map { ": \($0.rawValue)" } ?? ""
                self?.errorMessage = "Stream is not responding\(reason)"
                self?.schedulePlaybackRecovery(
                    for: item,
                    reason: "Stream is not responding",
                    delay: .seconds(1),
                    priority: .hard
                )
            }
        }
    }

    private func handleTimeControlChange(player: AVPlayer, item: AVPlayerItem) {
        guard isPresentingPlayer, player.currentItem?.status == .readyToPlay else { return }

        switch player.timeControlStatus {
        case .paused:
            Self.logger.info("Player timeControlStatus paused current=\(self.currentChannel?.name ?? "none", privacy: .private)")
            waitingRecoveryTask?.cancel()
            waitingRecoveryTask = nil
            stablePlaybackTask?.cancel()
            stablePlaybackTask = nil
        case .playing:
            Self.logger.info("Player timeControlStatus playing current=\(self.currentChannel?.name ?? "none", privacy: .private)")
            isUserPaused = false
            if errorMessage != nil {
                errorMessage = nil
            }
            isRetryAvailable = false
            waitingRecoveryTask?.cancel()
            waitingRecoveryTask = nil
            scheduleStablePlaybackReset(for: item)
        case .waitingToPlayAtSpecifiedRate:
            Self.logger.info("Player timeControlStatus waiting reason=\(player.reasonForWaitingToPlay?.rawValue ?? "none", privacy: .public)")
            stablePlaybackTask?.cancel()
            stablePlaybackTask = nil
            scheduleWaitingRecovery(for: item)
        @unknown default:
            Self.logger.info("Player timeControlStatus unknown")
        }
    }

    private func handleItemStatusChange(_ item: AVPlayerItem) {
        switch item.status {
        case .readyToPlay:
            Self.logger.info("Item readyToPlay current=\(self.currentChannel?.name ?? "none", privacy: .private)")
            avPlayerEngine?.updateNowPlayingLiveStatus(for: item)
            guard shouldSeekToLiveOnReady,
                  let player = avPlayerEngine?.player,
                  player.currentItem === item else { return }
            shouldSeekToLiveOnReady = false
            seekToLiveEdge(on: player, item: item, allowsBackwardSeek: true, reason: "Recovered item ready")
        case .failed:
            handleItemFailure(item, fallback: "Cannot play")
        default:
            Self.logger.info("Item status unknown/currently loading")
        }
    }

    private func handleStall(_ item: AVPlayerItem) {
        guard avPlayerEngine?.player.currentItem === item else { return }
        errorMessage = appLocalized("Playback stalled while buffering")
        Self.logger.warning("Item playback stalled")
        attemptSoftRecovery(for: item, reason: "Playback stalled")
    }

    private func handleNewErrorLogEntry(_ item: AVPlayerItem, player: AVPlayer) {
        guard avPlayerEngine?.player.currentItem === item,
              item.status == .failed || player.timeControlStatus != .playing else { return }
        errorMessage = playbackFailureDescription(for: item, fallback: "Playback error")
        logItemErrorDetails(for: item)
        Self.logger.error(
            """
            Item new error log while status=\(item.status.rawValue, privacy: .public) \
            timeControl=\(player.timeControlStatus.rawValue, privacy: .public)
            """
        )
        logErrorLog(for: item)
        scheduleRecoveryIfAllowed(for: item, reason: "Playback resource unavailable", delay: .seconds(1))
    }

    private func handleItemFailure(_ item: AVPlayerItem, fallback: String) {
        guard avPlayerEngine?.player.currentItem === item else { return }
        errorMessage = playbackFailureDescription(for: item, fallback: fallback)
        Self.logger.error("Item failed fallback=\(Self.redacted(item.error?.localizedDescription ?? fallback), privacy: .private)")
        logItemErrorDetails(for: item)
        logErrorLog(for: item)
        scheduleRecoveryIfAllowed(for: item, reason: "Playback failed", delay: .seconds(2))
    }

    func cleanupObservers() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        playerTimeControlObservation?.invalidate()
        playerTimeControlObservation = nil
        stallTask?.cancel()
        stallTask = nil
        waitingRecoveryTask?.cancel()
        waitingRecoveryTask = nil
        recoveryTask?.cancel()
        recoveryTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil
        httpProbeTask?.cancel()
        httpProbeTask = nil
        pendingRecoveryPriority = nil
        if let obs = failedObserver {
            NotificationCenter.default.removeObserver(obs)
            failedObserver = nil
        }
        if let obs = stalledObserver {
            NotificationCenter.default.removeObserver(obs)
            stalledObserver = nil
        }
        if let obs = errorLogObserver {
            NotificationCenter.default.removeObserver(obs)
            errorLogObserver = nil
        }
    }
}

extension PlayerViewModel {
    public var avPlayerEngine: AVPlayerEngine? {
        engine as? AVPlayerEngine
    }

    public var hasPrevious: Bool {
        previousChannel != nil
    }

    public var hasNext: Bool {
        nextChannel != nil
    }

    public var nextChannel: Channel? {
        guard let currentIndex, currentIndex + 1 < channelList.count else { return nil }
        return channelList[currentIndex + 1]
    }

    public var previousChannel: Channel? {
        guard let currentIndex, currentIndex > 0 else { return nil }
        return channelList[currentIndex - 1]
    }

    public var channelPosition: String? {
        guard let currentIndex else { return nil }
        return "\(currentIndex + 1) / \(channelList.count)"
    }

    public func play(_ channel: Channel, in list: [Channel] = []) {
        if !list.elementsEqual(channelList, by: { $0.id == $1.id }) {
            channelList = list
        }
        isPresentingPlayer = true
        switchTo(channel, at: list.firstIndex { $0.id == channel.id })
    }

    public func seekToLive() {
        if let player = avPlayerEngine?.player,
           let item = player.currentItem
        {
            seekToLiveEdge(on: player, item: item, allowsBackwardSeek: true, reason: "User seek to live")
            player.play()
        } else {
            engine.seekToLive()
        }
    }

    public func retryCurrentChannel() {
        guard let channel = currentChannel else { return }
        switchTo(channel, at: currentIndex)
    }

    public func handlePictureInPictureStopped(restoredUI: Bool) {
        if !restoredUI {
            stop()
        }
    }

    public func togglePlayback() {
        if let player = avPlayerEngine?.player {
            isUserPaused = player.timeControlStatus != .paused
            Self.logger.info(
                """
                Toggle playback willUserPause=\(self.isUserPaused, privacy: .public) \
                currentStatus=\(player.timeControlStatus.rawValue, privacy: .public)
                """
            )
        }
        engine.togglePlayback()
    }

    public func playPrevious() {
        guard let currentIndex, let previousChannel else { return }
        switchTo(previousChannel, at: currentIndex - 1)
    }

    public func playNext() {
        guard let currentIndex, let nextChannel else { return }
        switchTo(nextChannel, at: currentIndex + 1)
    }

    private func switchTo(_ channel: Channel, at index: Int?) {
        errorMessage = nil
        isRetryAvailable = false
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        currentChannel = channel
        currentIndex = index
        Self.logger.info(
            "Play channel=\(channel.name, privacy: .private) url=\(Self.redactedURL(channel.streamURL), privacy: .private)"
        )
        cleanupObservers()
        engine.play(channel: channel)
        onChannelPlayed?(channel)
        observePlayback()
    }

    public func stop() {
        cleanupObservers()
        engine.stop()
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        isRetryAvailable = false
        currentChannel = nil
        currentIndex = nil
        channelList = []
        isPresentingPlayer = false
        errorMessage = nil
    }
}
