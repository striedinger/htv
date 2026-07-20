import AVFoundation
import CoreMedia
import Foundation
import Observation
import os
import HTVCore

@MainActor
@Observable
public final class PlayerViewModel {
    public private(set) var currentChannel: Channel?
    public private(set) var isPresentingPlayer = false
    public private(set) var channelList: [Channel] = []
    public var errorMessage: String?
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
                guard let self,
                      self.isPresentingPlayer,
                      player.currentItem?.status == .readyToPlay else { return }

                switch player.timeControlStatus {
                case .paused:
                    Self.logger.info("Player timeControlStatus paused current=\(self.currentChannel?.name ?? "none", privacy: .private)")
                    self.waitingRecoveryTask?.cancel()
                    self.waitingRecoveryTask = nil
                    self.stablePlaybackTask?.cancel()
                    self.stablePlaybackTask = nil
                case .playing:
                    Self.logger.info("Player timeControlStatus playing current=\(self.currentChannel?.name ?? "none", privacy: .private)")
                    self.isUserPaused = false
                    self.waitingRecoveryTask?.cancel()
                    self.waitingRecoveryTask = nil
                    self.scheduleStablePlaybackReset(for: item)
                case .waitingToPlayAtSpecifiedRate:
                    Self.logger.info("Player timeControlStatus waiting reason=\(player.reasonForWaitingToPlay?.rawValue ?? "none", privacy: .public)")
                    self.stablePlaybackTask?.cancel()
                    self.stablePlaybackTask = nil
                    self.scheduleWaitingRecovery(for: item)
                @unknown default:
                    Self.logger.info("Player timeControlStatus unknown")
                    break
                }
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                switch item.status {
                case .readyToPlay:
                    Self.logger.info("Item readyToPlay current=\(self?.currentChannel?.name ?? "none", privacy: .private)")
                    if let self,
                       self.shouldSeekToLiveOnReady,
                       self.avPlayerEngine?.player.currentItem === item,
                       let player = self.avPlayerEngine?.player {
                        self.shouldSeekToLiveOnReady = false
                        self.seekToLiveEdge(on: player, item: item, allowsBackwardSeek: true, reason: "Recovered item ready")
                    }
                case .failed:
                    guard self?.avPlayerEngine?.player.currentItem === item else { return }
                    self?.errorMessage = self?.playbackFailureDescription(for: item, fallback: "Cannot play")
                    Self.logger.error("Item failed error=\(Self.redacted(item.error?.localizedDescription ?? "none"), privacy: .private)")
                    self?.logItemErrorDetails(for: item)
                    self?.logErrorLog(for: item)
                    self?.scheduleRecoveryIfAllowed(for: item, reason: "Playback failed", delay: .seconds(2))
                default:
                    Self.logger.info("Item status unknown/currently loading")
                    break
                }
            }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let fallback = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Playback failed"
            Task { @MainActor [weak self] in
                guard let self,
                      self.avPlayerEngine?.player.currentItem === item else { return }
                self.errorMessage = self.playbackFailureDescription(for: item, fallback: fallback)
                Self.logger.error("Item failedToPlayToEnd fallback=\(Self.redacted(fallback), privacy: .private)")
                self.logItemErrorDetails(for: item)
                self.logErrorLog(for: item)
                self.scheduleRecoveryIfAllowed(for: item, reason: "Playback failed", delay: .seconds(2))
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.avPlayerEngine?.player.currentItem === item else { return }
                self.errorMessage = "Playback stalled while buffering"
                Self.logger.warning("Item playback stalled")
                self.attemptSoftRecovery(for: item, reason: "Playback stalled")
            }
        }

        errorLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewErrorLogEntry,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.avPlayerEngine?.player.currentItem === item,
                      item.status == .failed || player.timeControlStatus != .playing else { return }
                self.errorMessage = self.playbackFailureDescription(for: item, fallback: "Playback error")
                self.logItemErrorDetails(for: item)
                Self.logger.error(
                    """
                    Item new error log while status=\(item.status.rawValue, privacy: .public) \
                    timeControl=\(player.timeControlStatus.rawValue, privacy: .public)
                    """
                )
                self.logErrorLog(for: item)
                self.scheduleRecoveryIfAllowed(for: item, reason: "Playback resource unavailable", delay: .seconds(1))
            }
        }

        stallTask = Task { [weak self, weak player, weak item] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            guard let item else { return }
            guard self?.avPlayerEngine?.player.currentItem === item else { return }
            if item.status != .readyToPlay {
                let reason = player?.reasonForWaitingToPlay.map { ": \($0.rawValue)" } ?? ""
                self?.errorMessage = "Stream is not responding\(reason)"
                self?.schedulePlaybackRecovery(
                    for: item,
                    reason: "Stream is not responding",
                    delay: .seconds(1),
                    shouldReconnectReadyItem: true,
                    ignoresUserPaused: false,
                    priority: .hard
                )
            }
        }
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

    public var avPlayerEngine: AVPlayerEngine? {
        engine as? AVPlayerEngine
    }

    public var hasPrevious: Bool {
        guard let channel = currentChannel else { return false }
        return currentIndex(for: channel) ?? 0 > 0
    }

    public var hasNext: Bool {
        guard let channel = currentChannel else { return false }
        guard let index = currentIndex(for: channel) else { return false }
        return index < channelList.count - 1
    }

    public var nextChannel: Channel? {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel),
              index < channelList.count - 1 else { return nil }
        return channelList[index + 1]
    }

    public var previousChannel: Channel? {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel),
              index > 0 else { return nil }
        return channelList[index - 1]
    }

    public var channelPosition: String? {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel) else { return nil }
        return "\(index + 1) / \(channelList.count)"
    }

    public func play(_ channel: Channel, in list: [Channel] = []) {
        errorMessage = nil
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        channelList = list
        currentChannel = channel
        isPresentingPlayer = true
        Self.logger.info("Play channel=\(channel.name, privacy: .private) url=\(channel.streamURL.absoluteString, privacy: .private)")
        cleanupObservers()
        engine.play(channel: channel)
        onChannelPlayed?(channel)
        observePlayback()
    }

    public func seekToLive() {
        guard let player = avPlayerEngine?.player,
              let item = player.currentItem else { return }
        seekToLiveEdge(on: player, item: item, allowsBackwardSeek: true, reason: "User seek to live")
        player.play()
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
        guard let channel = currentChannel,
              let index = currentIndex(for: channel), index > 0 else { return }
        let previous = channelList[index - 1]
        errorMessage = nil
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        currentChannel = previous
        cleanupObservers()
        engine.play(channel: previous)
        onChannelPlayed?(previous)
        observePlayback()
    }

    public func playNext() {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel), index < channelList.count - 1 else { return }
        let next = channelList[index + 1]
        errorMessage = nil
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        currentChannel = next
        cleanupObservers()
        engine.play(channel: next)
        onChannelPlayed?(next)
        observePlayback()
    }

    public func stop() {
        cleanupObservers()
        engine.stop()
        recoveryAttempts = 0
        shouldSeekToLiveOnReady = false
        isUserPaused = false
        currentChannel = nil
        channelList = []
        isPresentingPlayer = false
        errorMessage = nil
    }

    private func currentIndex(for channel: Channel) -> Int? {
        channelList.firstIndex(of: channel)
    }
}
