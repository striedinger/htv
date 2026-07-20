import Foundation

@MainActor
enum PerformanceLog {
    private static let start = ContinuousClock.now
    private static var lastEvent = start

    static func event(_ name: String) {
        #if DEBUG
        let now = ContinuousClock.now
        let elapsed = start.duration(to: now).milliseconds
        let delta = lastEvent.duration(to: now).milliseconds
        lastEvent = now
        print("Perf +\(delta)ms @\(elapsed)ms \(name)")
        #endif
    }
}

private extension Duration {
    var milliseconds: Int64 {
        components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000
    }
}
