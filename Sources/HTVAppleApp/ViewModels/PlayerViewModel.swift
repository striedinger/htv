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

    private static let maxRecoveryAttempts = 3
    private static let logger = Logger(subsystem: "com.hstriedinger.htv", category: "Playback")

    private let engine: any PlayerEngine
    private var itemStatusObservation: NSKeyValueObservation?
    private var playerTimeControlObservation: NSKeyValueObservation?
    private var failedObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var errorLogObserver: NSObjectProtocol?
    private var stallTask: Task<Void, Never>?
    private var waitingRecoveryTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var pendingRecoveryPriority: RecoveryPriority?
    private var recoveryAttempts = 0
    private var isUserPaused = false

    public init(engine: any PlayerEngine = AVPlayerEngine()) {
        self.engine = engine
    }

    private func observePlayback() {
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
                case .playing:
                    Self.logger.info("Player timeControlStatus playing current=\(self.currentChannel?.name ?? "none", privacy: .private)")
                    self.isUserPaused = false
                    self.recoveryAttempts = 0
                    self.waitingRecoveryTask?.cancel()
                    self.waitingRecoveryTask = nil
                case .waitingToPlayAtSpecifiedRate:
                    Self.logger.info("Player timeControlStatus waiting reason=\(player.reasonForWaitingToPlay?.rawValue ?? "none", privacy: .public)")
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
                case .failed:
                    self?.errorMessage = self?.playbackFailureDescription(for: item, fallback: "Cannot play")
                    Self.logger.error("Item failed error=\(item.error?.localizedDescription ?? "none", privacy: .public)")
                    self?.logErrorLog(for: item)
                    self?.schedulePlaybackRecovery(
                        for: item,
                        reason: "Playback failed",
                        delay: .seconds(2),
                        shouldReconnectReadyItem: true,
                        ignoresUserPaused: true,
                        priority: .fatal
                    )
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
                self?.errorMessage = self?.playbackFailureDescription(for: item, fallback: fallback)
                Self.logger.error("Item failedToPlayToEnd fallback=\(fallback, privacy: .public)")
                self?.logErrorLog(for: item)
                self?.schedulePlaybackRecovery(
                    for: item,
                    reason: "Playback failed",
                    delay: .seconds(2),
                    shouldReconnectReadyItem: true,
                    ignoresUserPaused: true,
                    priority: .fatal
                )
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.errorMessage = "Playback stalled while buffering"
                Self.logger.warning("Item playback stalled")
                self?.attemptSoftRecovery(for: item, reason: "Playback stalled")
            }
        }

        errorLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewErrorLogEntry,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard item.status == .failed || player.timeControlStatus != .playing else { return }
                self?.errorMessage = self?.playbackFailureDescription(for: item, fallback: "Playback error")
                Self.logger.error(
                    """
                    Item new error log while status=\(item.status.rawValue, privacy: .public) \
                    timeControl=\(player.timeControlStatus.rawValue, privacy: .public)
                    """
                )
                self?.logErrorLog(for: item)
                self?.schedulePlaybackRecovery(
                    for: item,
                    reason: "Playback resource unavailable",
                    delay: .seconds(1),
                    shouldReconnectReadyItem: true,
                    ignoresUserPaused: true,
                    priority: .fatal
                )
            }
        }

        stallTask = Task { [weak self, weak player] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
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

    private func cleanupObservers() {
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
        isUserPaused = false
        channelList = list
        currentChannel = channel
        isPresentingPlayer = true
        Self.logger.info("Play channel=\(channel.name, privacy: .private) url=\(channel.streamURL.absoluteString, privacy: .private)")
        engine.play(channel: channel)
        observePlayback()
    }

    public func seekToLive() {
        guard let player = avPlayerEngine?.player,
              let seekableRange = player.currentItem?.seekableTimeRanges.last?.timeRangeValue else { return }
        let livePosition = CMTimeAdd(seekableRange.start, seekableRange.duration)
        player.seek(to: livePosition)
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
        isUserPaused = false
        currentChannel = previous
        engine.play(channel: previous)
        observePlayback()
    }

    public func playNext() {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel), index < channelList.count - 1 else { return }
        let next = channelList[index + 1]
        errorMessage = nil
        recoveryAttempts = 0
        isUserPaused = false
        currentChannel = next
        engine.play(channel: next)
        observePlayback()
    }

    public func stop() {
        engine.stop()
        cleanupObservers()
        recoveryAttempts = 0
        isUserPaused = false
        currentChannel = nil
        channelList = []
        isPresentingPlayer = false
        errorMessage = nil
    }

    private func currentIndex(for channel: Channel) -> Int? {
        channelList.firstIndex(of: channel)
    }

    private func attemptSoftRecovery(for item: AVPlayerItem, reason: String) {
        guard !isUserPaused,
              let player = avPlayerEngine?.player else { return }

        if let seekableRange = item.seekableTimeRanges.last?.timeRangeValue {
            let livePosition = CMTimeAdd(seekableRange.start, seekableRange.duration)
            Self.logger.info("Soft recovery seeking to live edge")
            player.seek(to: livePosition, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()

        schedulePlaybackRecovery(
            for: item,
            reason: reason,
            delay: .seconds(30),
            shouldReconnectReadyItem: false,
            ignoresUserPaused: false,
            priority: .soft
        )
    }

    private func scheduleWaitingRecovery(for item: AVPlayerItem) {
        guard !isUserPaused,
              waitingRecoveryTask == nil else { return }

        waitingRecoveryTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      let item,
                      !self.isUserPaused,
                      self.avPlayerEngine?.player.currentItem === item,
                      self.avPlayerEngine?.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }

                self.errorMessage = "Still buffering"
                Self.logger.warning("Waiting recovery firing for stuck waitingToPlayAtSpecifiedRate")
                self.attemptSoftRecovery(for: item, reason: "Still buffering")
                self.waitingRecoveryTask = nil
            }
        }
    }

    private func schedulePlaybackRecovery(
        for item: AVPlayerItem,
        reason: String,
        delay: Duration,
        shouldReconnectReadyItem: Bool,
        ignoresUserPaused: Bool,
        priority: RecoveryPriority
    ) {
        guard let player = avPlayerEngine?.player,
              let channel = currentChannel,
              ignoresUserPaused || !isUserPaused,
              recoveryAttempts < Self.maxRecoveryAttempts else { return }

        if let pendingRecoveryPriority,
           pendingRecoveryPriority.rawValue >= priority.rawValue {
            Self.logger.info(
                """
                Skip recovery reason=\(reason, privacy: .public) \
                existingPriority=\(pendingRecoveryPriority.rawValue, privacy: .public) \
                newPriority=\(priority.rawValue, privacy: .public)
                """
            )
            return
        }

        let channelID = channel.id
        recoveryTask?.cancel()
        recoveryTask = nil
        pendingRecoveryPriority = nil

        recoveryAttempts += 1
        let attempt = recoveryAttempts
        pendingRecoveryPriority = priority
        Self.logger.warning(
            """
            Schedule recovery reason=\(reason, privacy: .public) \
            attempt=\(attempt, privacy: .public) \
            priority=\(priority.rawValue, privacy: .public)
            """
        )
        recoveryTask = Task { [weak self, weak player, weak item] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                defer {
                    self?.recoveryTask = nil
                    self?.pendingRecoveryPriority = nil
                }

                guard let item,
                      let player else {
                    Self.logger.warning("Recovery aborted: item/player deallocated")
                    return
                }

                guard let self,
                      self.currentChannel?.id == channelID,
                      ignoresUserPaused || !self.isUserPaused,
                      player.currentItem === item,
                      item.status == .failed ||
                      shouldReconnectReadyItem && (item.status != .readyToPlay || player.timeControlStatus != .playing) else {
                    Self.logger.info(
                        """
                        Recovery skipped at fire itemStatus=\(item.status.rawValue, privacy: .public) \
                        timeControl=\(player.timeControlStatus.rawValue, privacy: .public) \
                        userPaused=\(self?.isUserPaused ?? false, privacy: .public)
                        """
                    )
                    return
                }

                self.errorMessage = "\(reason). Reconnecting \(attempt)/\(Self.maxRecoveryAttempts)..."
                Self.logger.warning("Recovery firing reason=\(reason, privacy: .public) attempt=\(attempt, privacy: .public)")
                self.engine.play(channel: channel)
                self.observePlayback()
            }
        }
    }

    private func playbackFailureDescription(for item: AVPlayerItem, fallback: String) -> String {
        var parts: [String] = []

        if let error = item.error {
            parts.append(error.localizedDescription)
        } else {
            parts.append(fallback)
        }

        if let event = item.errorLog()?.events.last {
            if event.errorStatusCode != 0 {
                parts.append("status \(event.errorStatusCode)")
            }
            if let uri = event.uri, !uri.isEmpty {
                parts.append("uri \(uri)")
            }
            if let comment = event.errorComment, !comment.isEmpty {
                parts.append(comment)
            }
            if !event.errorDomain.isEmpty {
                parts.append(event.errorDomain)
            }
            if let serverAddress = event.serverAddress, !serverAddress.isEmpty {
                parts.append("server \(serverAddress)")
            }
        }

        return "Cannot play: \(parts.joined(separator: " | "))"
    }

    private func logErrorLog(for item: AVPlayerItem) {
        guard let event = item.errorLog()?.events.last else {
            Self.logger.error("ErrorLog empty")
            return
        }

        Self.logger.error(
            """
            ErrorLog status=\(event.errorStatusCode, privacy: .public) \
            domain=\(event.errorDomain, privacy: .public) \
            comment=\(event.errorComment ?? "none", privacy: .public) \
            uri=\(event.uri ?? "none", privacy: .private) \
            server=\(event.serverAddress ?? "none", privacy: .private)
            """
        )

        if let headers = event.allHTTPResponseHeaderFields {
            Self.logger.error("ErrorLog headers=\(String(describing: headers), privacy: .private)")
        }
    }
}

private enum RecoveryPriority: Int {
    case soft = 0
    case hard = 1
    case fatal = 2
}
