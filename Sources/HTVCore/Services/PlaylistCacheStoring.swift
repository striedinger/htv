import Foundation

public protocol PlaylistCacheStoring: Sendable {
    func loadCache() async throws -> PlaylistCache?
    func save(_ cache: PlaylistCache) async throws
    func clear() async throws
}

public actor InMemoryPlaylistCacheStore: PlaylistCacheStoring {
    private var cache: PlaylistCache?

    public init(cache: PlaylistCache? = nil) {
        self.cache = cache
    }

    public func loadCache() async throws -> PlaylistCache? {
        cache
    }

    public func save(_ cache: PlaylistCache) async throws {
        self.cache = cache
    }

    public func clear() async throws {
        cache = nil
    }
}

public enum PlaylistCacheFile {
    public static func defaultURL(fileManager: FileManager = .default) -> URL {
        baseDirectoryURL(fileManager: fileManager)
            .appendingPathComponent("playlist-cache.enc", isDirectory: false)
    }

    private static func baseDirectoryURL(fileManager: FileManager = .default) -> URL {
        let baseURL = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ))
            ?? (try? fileManager.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ))
            ?? fileManager.temporaryDirectory

        return baseURL.appendingPathComponent("HTV", isDirectory: true)
    }
}
