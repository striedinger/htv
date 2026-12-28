import Foundation
@preconcurrency import M3UKit

public protocol PlaylistLoading: Sendable {
    func loadPlaylist(from source: PlaylistSource) async throws -> Playlist
}

public enum PlaylistLoadingError: LocalizedError, Equatable {
    case invalidSource
    case invalidEncoding
    case invalidResponseStatus(Int)
    case emptyPlaylist
    case responseTooLarge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidSource:
            coreLocalized("The playlist source is not valid.")
        case .invalidEncoding:
            coreLocalized("The playlist could not be decoded as text.")
        case let .invalidResponseStatus(statusCode):
            coreLocalized("The playlist source returned HTTP status \(statusCode).")
        case .emptyPlaylist:
            coreLocalized("The playlist did not contain any playable channels.")
        case let .responseTooLarge(maximumBytes):
            coreLocalized("The playlist exceeds the \(maximumBytes / 1024 / 1024) MB size limit.")
        }
    }
}

public struct RemotePlaylistLoader: PlaylistLoading {
    private static let maximumPlaylistBytes = 100 * 1024 * 1024
    private static let maximumPastedPlaylistBytes = 20 * 1024 * 1024

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func loadPlaylist(from source: PlaylistSource) async throws -> Playlist {
        switch source.kind {
        case .demo:
            Playlist(
                title: Playlist.sample.title,
                source: source,
                sourceID: source.id,
                channels: Playlist.sample.channels.map { channel in
                    Channel(
                        id: Channel.stableID(sourceID: source.id, identity: channel.streamURL.absoluteString),
                        name: channel.name,
                        streamURL: channel.streamURL,
                        logoURL: channel.logoURL,
                        groupTitle: channel.groupTitle
                    )
                }
            )
        case .remote:
            try await loadRemotePlaylist(from: source)
        case .pasted:
            try await loadPastedPlaylist(from: source)
        case .xtream:
            try await loadXtreamPlaylist(from: source)
        }
    }

    private func loadRemotePlaylist(from source: PlaylistSource) async throws -> Playlist {
        guard
            let value = source.value,
            let url = URL(string: value),
            Self.isSupportedNetworkURL(url)
        else {
            throw PlaylistLoadingError.invalidSource
        }

        let data = try await fetchData(from: url)

        guard !data.isEmpty else {
            throw PlaylistLoadingError.emptyPlaylist
        }

        let rawString = try decodePlaylistString(from: data)
        return try await parsePlaylist(
            rawString,
            source: source,
            fallbackTitle: url.host ?? "Imported Playlist",
            originalURL: url
        )
    }

    private func loadPastedPlaylist(from source: PlaylistSource) async throws -> Playlist {
        guard let value = source.value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PlaylistLoadingError.invalidSource
        }

        guard value.utf8.count <= Self.maximumPastedPlaylistBytes else {
            throw PlaylistLoadingError.responseTooLarge(Self.maximumPastedPlaylistBytes)
        }

        return try await parsePlaylist(
            value,
            source: source,
            fallbackTitle: "Imported Playlist",
            originalURL: nil
        )
    }

    private func parsePlaylist(
        _ rawString: String,
        source: PlaylistSource,
        fallbackTitle: String,
        originalURL: URL?
    ) async throws -> Playlist {
        let normalizedString = normalizePlaylistString(rawString)
        let (cleanedString, headersByURL) = extractVLCStreamHeaders(from: normalizedString)
        let parsedPlaylist = try await PlaylistParser().parse(cleanedString)
        var identities = UniqueIdentities()
        let channels = parsedPlaylist.medias.map { media in
            let identity = firstNonEmpty(media.attributes.id).map { "tvg-id:\($0)" } ?? "url:\(media.url.absoluteString)"
            let headers = headersByURL[media.url.absoluteString] ?? [:]
            return makeChannel(
                from: media,
                id: Channel.stableID(sourceID: source.id, identity: identities.claim(identity)),
                httpHeaders: headers
            )
        }

        guard !channels.isEmpty else {
            throw PlaylistLoadingError.emptyPlaylist
        }

        return Playlist(
            title: fallbackTitle,
            source: source,
            loadedAt: .now,
            originalURL: originalURL,
            channels: channels
        )
    }

    private func decodePlaylistString(from data: Data) throws -> String {
        let candidateEncodings: [String.Encoding] = [
            .utf8,
            .unicode,
            .utf16,
            .utf16LittleEndian,
            .utf16BigEndian,
            .isoLatin1,
            .windowsCP1252,
        ]

        for encoding in candidateEncodings {
            if let rawString = String(data: data, encoding: encoding) {
                return rawString
            }
        }

        throw PlaylistLoadingError.invalidEncoding
    }

    private func normalizePlaylistString(_ rawString: String) -> String {
        let withoutBOM: Substring = rawString.hasPrefix("\u{FEFF}") ? rawString.dropFirst() : rawString[...]
        let trimmed = withoutBOM.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("#EXTM3U") {
            return trimmed
        }

        if trimmed.contains("#EXTINF:") {
            return "#EXTM3U\n\(trimmed)"
        }

        return trimmed
    }

    private func extractVLCStreamHeaders(from playlistString: String) -> (String, [String: [String: String]]) {
        guard playlistString.contains("#EXTVLCOPT:") else { return (playlistString, [:]) }

        var cleanedLines: [String] = []
        var result: [String: [String: String]] = [:]
        var pendingHeaders: [String: String] = [:]

        playlistString.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return }

            if trimmed.hasPrefix("#EXTVLCOPT:") {
                let option = trimmed.dropFirst("#EXTVLCOPT:".count)
                if let range = option.range(of: "=") {
                    let key = option[..<range.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = option[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty {
                        if key == "http-user-agent" {
                            pendingHeaders["User-Agent"] = value
                        } else if key == "http-referrer" {
                            pendingHeaders["Referer"] = value
                        }
                    }
                }
                return
            }

            cleanedLines.append(line)
            if trimmed.hasPrefix("#") {
                if trimmed.hasPrefix("#EXTINF:") {
                    pendingHeaders.removeAll(keepingCapacity: true)
                }
            } else if !pendingHeaders.isEmpty {
                result[trimmed] = pendingHeaders
                pendingHeaders.removeAll(keepingCapacity: true)
            }
        }

        return (cleanedLines.joined(separator: "\n"), result)
    }

    private func makeChannel(from media: M3UKit.Playlist.Media, id: UUID, httpHeaders: [String: String]) -> Channel {
        let rawName = media.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let attributeName = media.attributes.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = firstNonEmpty(attributeName, rawName) ?? media.url.absoluteString

        return Channel(
            id: id,
            name: resolvedName,
            streamURL: media.url,
            logoURL: makeURL(from: media.attributes.logo),
            groupTitle: firstNonEmpty(media.attributes.groupTitle, media.attributes.country) ?? "Ungrouped",
            tvgID: media.attributes.id,
            tvgName: media.attributes.name,
            metadata: metadata(from: media),
            httpHeaders: httpHeaders
        )
    }

    private func makeURL(from string: String?) -> URL? {
        guard let value = firstNonEmpty(string) else {
            return nil
        }

        return URL(string: value)
    }

    private func metadata(from media: M3UKit.Playlist.Media) -> [String: String] {
        var metadata: [String: String] = [:]

        metadata["kind"] = media.kind.rawValue
        metadata["duration"] = String(media.duration)

        if let groupTitle = media.attributes.groupTitle {
            metadata["groupTitle"] = groupTitle
        }

        if let country = media.attributes.country {
            metadata["country"] = country
        }

        if let language = media.attributes.language {
            metadata["language"] = language
        }

        if let logo = media.attributes.logo {
            metadata["logo"] = logo
        }

        if let channelNumber = media.attributes.channelNumber {
            metadata["channelNumber"] = channelNumber
        }

        if let shift = media.attributes.shift {
            metadata["shift"] = shift
        }

        if let seasonNumber = media.attributes.seasonNumber {
            metadata["seasonNumber"] = String(seasonNumber)
        }

        if let episodeNumber = media.attributes.episodeNumber {
            metadata["episodeNumber"] = String(episodeNumber)
        }

        return metadata
    }
}

extension RemotePlaylistLoader {
    func fetchData(from url: URL) async throws -> Data {
        guard Self.isSupportedNetworkURL(url) else {
            throw PlaylistLoadingError.invalidSource
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (fileURL, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        try validateHTTPResponse(response)

        let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.maximumPlaylistBytes else {
            throw PlaylistLoadingError.responseTooLarge(Self.maximumPlaylistBytes)
        }
        return try Data(contentsOf: fileURL)
    }

    private static func isSupportedNetworkURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode)
        {
            throw PlaylistLoadingError.invalidResponseStatus(httpResponse.statusCode)
        }
    }

    private func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            guard let value else {
                continue
            }

            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        return nil
    }
}

/// Playlists often repeat a tvg-id or URL (HD/SD variants, duplicated entries). Suffixing repeats keeps
/// channel IDs unique for SwiftUI identity and favorites while staying stable across refreshes.
struct UniqueIdentities {
    private var counts: [String: Int] = [:]

    mutating func claim(_ identity: String) -> String {
        let count = counts[identity, default: 0]
        counts[identity] = count + 1
        return count == 0 ? identity : "\(identity)#\(count)"
    }
}
