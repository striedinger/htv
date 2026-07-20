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

public actor JSONPlaylistCacheStore: PlaylistCacheStoring {
    private let fileURL: URL
    private let fileManager: FileManager
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    public func loadCache() async throws -> PlaylistCache? {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return nil
        }

        let data = try Data(contentsOf: fileURL)
        return try decoder.decode(PlaylistCache.self, from: data)
    }

    public func save(_ cache: PlaylistCache) async throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try encoder.encode(cache)
        try data.write(to: fileURL, options: .atomic)
    }

    public func clear() async throws {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return
        }

        try fileManager.removeItem(at: fileURL)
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
