import Foundation

public enum PlayerEngineKind: String, Codable, Hashable, CaseIterable, Sendable {
    case avPlayer
    case ksPlayer
}

@MainActor
public protocol PlayerEngine: AnyObject {
    var kind: PlayerEngineKind { get }
    var currentChannel: Channel? { get }

    func play(channel: Channel)
    func play()
    func pause()
    func togglePlayback()
    func seekToLive()
    func stop()
}

public extension PlayerEngine {
    func seekToLive() {}
}
