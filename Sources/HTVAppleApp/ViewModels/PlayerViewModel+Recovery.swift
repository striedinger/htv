import AVFoundation
import CoreMedia
import os

extension PlayerViewModel {
    func attemptSoftRecovery(for item: AVPlayerItem, reason: String) {
        guard !isUserPaused,
              let player = avPlayerEngine?.player else { return }

        seekToLiveEdge(on: player, item: item, allowsBackwardSeek: false, reason: "Soft recovery")
        player.play()

        schedulePlaybackRecovery(
            for: item,
            reason: reason,
            delay: .seconds(30),
            priority: .soft
        )
    }

    func scheduleWaitingRecovery(for item: AVPlayerItem) {
        guard !isUserPaused,
              waitingRecoveryTask == nil else { return }

        waitingRecoveryTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                defer { self?.waitingRecoveryTask = nil }

                guard let self,
                      let item,
                      !self.isUserPaused,
                      self.avPlayerEngine?.player.currentItem === item,
                      self.avPlayerEngine?.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }

                self.errorMessage = appLocalized("Still buffering")
                Self.logger.warning("Waiting recovery firing for stuck waitingToPlayAtSpecifiedRate")
                self.attemptSoftRecovery(for: item, reason: "Still buffering")
            }
        }
    }

    func schedulePlaybackRecovery(
        for item: AVPlayerItem,
        reason: String,
        delay: Duration,
        priority: RecoveryPriority
    ) {
        guard let player = avPlayerEngine?.player,
              let channel = currentChannel,
              priority.ignoresUserPaused || !isUserPaused else { return }

        guard recoveryAttempts < Self.maxRecoveryAttempts else {
            isRetryAvailable = true
            errorMessage = appLocalized("This channel isn't playing right now. Tap Try Again or choose another channel.")
            return
        }

        if let pendingRecoveryPriority,
           pendingRecoveryPriority.rawValue >= priority.rawValue
        {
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

        let attempt = recoveryAttempts + 1
        let effectiveDelay = priority == .soft ? delay : Self.backoffDelay(forAttempt: attempt)
        pendingRecoveryPriority = priority
        Self.logger.warning(
            """
            Schedule recovery reason=\(reason, privacy: .public) \
            attempt=\(attempt, privacy: .public) \
            priority=\(priority.rawValue, privacy: .public)
            """
        )
        recoveryTask = Task { [weak self, weak player, weak item] in
            try? await Task.sleep(for: effectiveDelay)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                defer {
                    self?.recoveryTask = nil
                    self?.pendingRecoveryPriority = nil
                }

                guard let self, let item, let player else {
                    Self.logger.warning("Recovery aborted: model/item/player deallocated")
                    return
                }
                guard self.recoveryIsStillNeeded(item: item, player: player, channelID: channelID, priority: priority) else { return }

                self.isRetryAvailable = false
                self.errorMessage = appLocalized("Reconnecting (\(attempt) of \(Self.maxRecoveryAttempts))...")
                self.recoveryAttempts = attempt
                Self.logger.warning("Recovery firing reason=\(reason, privacy: .public) attempt=\(attempt, privacy: .public)")
                self.shouldSeekToLiveOnReady = true
                self.cleanupObservers()
                self.engine.play(channel: channel)
                self.observePlayback()
            }
        }
    }

    static func backoffDelay(forAttempt attempt: Int) -> Duration {
        let baseSeconds = min(pow(2.0, Double(max(1, attempt))), 8.0)
        let jitter = Double.random(in: 0 ... 0.5)
        return .milliseconds(Int((baseSeconds + jitter) * 1000))
    }

    private func recoveryIsStillNeeded(item: AVPlayerItem, player: AVPlayer, channelID: UUID, priority: RecoveryPriority) -> Bool {
        let isNeeded = currentChannel?.id == channelID
            && (priority.ignoresUserPaused || !isUserPaused)
            && player.currentItem === item
            && (item.status == .failed
                || priority.reconnectsReadyItem && (item.status != .readyToPlay || player.timeControlStatus != .playing))
        if !isNeeded {
            Self.logger.info(
                """
                Recovery skipped at fire itemStatus=\(item.status.rawValue, privacy: .public) \
                timeControl=\(player.timeControlStatus.rawValue, privacy: .public) \
                userPaused=\(self.isUserPaused, privacy: .public)
                """
            )
        }
        return isNeeded
    }

    func scheduleRecoveryIfAllowed(for item: AVPlayerItem, reason: String, delay: Duration) {
        if let status = blockingHTTPStatus(for: item) {
            isRetryAvailable = true
            errorMessage = Self.blockingHTTPMessage(for: status)
            Self.logger.error("Recovery blocked reason=\(reason, privacy: .public) httpStatus=\(status, privacy: .public)")
            return
        }

        schedulePlaybackRecovery(
            for: item,
            reason: reason,
            delay: delay,
            priority: .fatal
        )
    }

    func seekToLiveEdge(on player: AVPlayer, item: AVPlayerItem, allowsBackwardSeek: Bool, reason: String) {
        guard let seekableRange = item.seekableTimeRanges.last?.timeRangeValue else {
            Self.logger.info("Live edge seek skipped reason=\(reason, privacy: .public) no seekable range")
            return
        }

        let livePosition = CMTimeAdd(seekableRange.start, seekableRange.duration)
        let offset = CMTime(seconds: 2, preferredTimescale: 600)
        let target = CMTimeCompare(seekableRange.duration, offset) > 0 ? CMTimeSubtract(livePosition, offset) : livePosition
        let current = player.currentTime()

        guard allowsBackwardSeek || CMTimeCompare(target, current) > 0 else {
            Self.logger.info(
                """
                Live edge seek skipped reason=\(reason, privacy: .public) \
                target=\(target.seconds, privacy: .public) \
                current=\(current.seconds, privacy: .public)
                """
            )
            return
        }

        Self.logger.info(
            """
            Live edge seek reason=\(reason, privacy: .public) \
            target=\(target.seconds, privacy: .public) \
            current=\(current.seconds, privacy: .public) \
            allowsBackward=\(allowsBackwardSeek, privacy: .public)
            """
        )
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func scheduleStablePlaybackReset(for item: AVPlayerItem) {
        stablePlaybackTask?.cancel()
        stablePlaybackTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      let item,
                      self.avPlayerEngine?.player.currentItem === item,
                      self.avPlayerEngine?.player.timeControlStatus == .playing else { return }
                self.recoveryAttempts = 0
                self.stablePlaybackTask = nil
            }
        }
    }
}

enum RecoveryPriority: Int {
    case soft = 0
    case hard = 1
    case fatal = 2

    var reconnectsReadyItem: Bool {
        self != .soft
    }

    var ignoresUserPaused: Bool {
        self == .fatal
    }
}
