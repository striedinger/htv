import AVFoundation
import CoreMedia
import Foundation
import Observation
import HTVCore

@MainActor
@Observable
public final class PlayerViewModel {
    public private(set) var currentChannel: Channel?
    public private(set) var isPresentingPlayer = false
    public private(set) var channelList: [Channel] = []
    public var errorMessage: String?

    private let engine: any PlayerEngine
    private var itemStatusObservation: NSKeyValueObservation?
    private var failedObserver: NSObjectProtocol?
    private var stallTask: Task<Void, Never>?

    public init(engine: any PlayerEngine = AVPlayerEngine()) {
        self.engine = engine
    }

    private func observePlayback() {
        cleanupObservers()

        guard let player = avPlayerEngine?.player,
              let item = player.currentItem else { return }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                if item.status == .failed {
                    let desc = item.error?.localizedDescription ?? "Unknown error"
                    self?.errorMessage = "Cannot play: \(desc)"
                }
            }
        }

        failedObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            guard let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error else { return }
            Task { @MainActor [weak self] in
                self?.errorMessage = "Playback error: \(error.localizedDescription)"
            }
        }

        stallTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            if item.status != .readyToPlay {
                self?.errorMessage = "Stream is not responding"
            }
        }
    }

    private func cleanupObservers() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        stallTask?.cancel()
        stallTask = nil
        if let obs = failedObserver {
            NotificationCenter.default.removeObserver(obs)
            failedObserver = nil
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
        channelList = list
        currentChannel = channel
        isPresentingPlayer = true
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

    public func playPrevious() {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel), index > 0 else { return }
        let previous = channelList[index - 1]
        errorMessage = nil
        currentChannel = previous
        engine.play(channel: previous)
        observePlayback()
    }

    public func playNext() {
        guard let channel = currentChannel,
              let index = currentIndex(for: channel), index < channelList.count - 1 else { return }
        let next = channelList[index + 1]
        errorMessage = nil
        currentChannel = next
        engine.play(channel: next)
        observePlayback()
    }

    public func stop() {
        engine.stop()
        cleanupObservers()
        currentChannel = nil
        channelList = []
        isPresentingPlayer = false
        errorMessage = nil
    }

    private func currentIndex(for channel: Channel) -> Int? {
        channelList.firstIndex(of: channel)
    }
}
