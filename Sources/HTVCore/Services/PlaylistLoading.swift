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
            "The playlist source is not valid."
        case .invalidEncoding:
            "The playlist could not be decoded as text."
        case let .invalidResponseStatus(statusCode):
            "The playlist source returned HTTP status \(statusCode)."
        case .emptyPlaylist:
            "The playlist did not contain any playable channels."
        case let .responseTooLarge(maximumBytes):
            "The playlist exceeds the \(maximumBytes / 1024 / 1024) MB size limit."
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
        let parsedPlaylist = try await PlaylistParser().parse(normalizedString)
        var identities = UniqueIdentities()
        let channels = parsedPlaylist.medias.map { media in
            let identity = firstNonEmpty(media.attributes.id).map { "tvg-id:\($0)" } ?? "url:\(media.url.absoluteString)"
            return makeChannel(from: media, id: Channel.stableID(sourceID: source.id, identity: identities.claim(identity)))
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
        let withoutBOM = rawString.replacingOccurrences(of: "\u{FEFF}", with: "")
        let trimmed = withoutBOM.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.hasPrefix("#EXTM3U") {
            return trimmed
        }

        if trimmed.contains("#EXTINF:") {
            return "#EXTM3U\n\(trimmed)"
        }

        return trimmed
    }

    private func makeChannel(from media: M3UKit.Playlist.Media, id: UUID) -> Channel {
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
            metadata: metadata(from: media)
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
    // MARK: - Xtream Codes

    private func loadXtreamPlaylist(from source: PlaylistSource) async throws -> Playlist {
        guard let creds = source.xtreamCredentials, let baseURL = creds.baseURL else {
            throw PlaylistLoadingError.invalidSource
        }

        async let categoriesTask = fetchXtreamCategories(baseURL: baseURL, creds: creds)
        async let streamsTask = fetchXtreamStreams(baseURL: baseURL, creds: creds)
        let categories = try await categoriesTask
        let streams = try await streamsTask

        let categoryMap = Dictionary(categories.map { ($0.categoryID, $0.categoryName) }, uniquingKeysWith: { first, _ in first })

        var identities = UniqueIdentities()
        let channels = streams.compactMap { stream -> Channel? in
            let streamURL = xtreamStreamURL(baseURL: baseURL, creds: creds, streamID: stream.streamID)
            guard let url = streamURL else { return nil }

            let groupTitle = stream.categoryID
                .flatMap { categoryMap[$0] }?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "Ungrouped"

            return Channel(
                id: Channel.stableID(sourceID: source.id, identity: identities.claim("xtream:\(stream.streamID)")),
                name: stream.name.trimmingCharacters(in: .whitespacesAndNewlines),
                streamURL: url,
                logoURL: stream.streamIcon.flatMap { URL(string: $0) },
                groupTitle: groupTitle.isEmpty ? "Ungrouped" : groupTitle,
                tvgID: stream.epgChannelID,
                tvgName: stream.name,
                metadata: ["xtreamStreamID": stream.streamID]
            )
        }

        guard !channels.isEmpty else {
            throw PlaylistLoadingError.emptyPlaylist
        }

        return Playlist(
            title: baseURL.host ?? "Xtream Playlist",
            source: source,
            loadedAt: .now,
            channels: channels
        )
    }

    private func fetchXtreamCategories(baseURL: URL, creds: XtreamCredentials) async throws -> [XtreamCategory] {
        let url = baseURL.appending(path: "player_api.php")
            .appending(queryItems: [
                URLQueryItem(name: "username", value: creds.username),
                URLQueryItem(name: "password", value: creds.password),
                URLQueryItem(name: "action", value: "get_live_categories"),
            ])

        let data = try await fetchData(from: url)

        let categories = try? JSONDecoder().decode([SafeDecodable<XtreamCategory>].self, from: data)
        return categories?.compactMap(\.value) ?? []
    }

    private func fetchXtreamStreams(baseURL: URL, creds: XtreamCredentials) async throws -> [XtreamStream] {
        let url = baseURL.appending(path: "player_api.php")
            .appending(queryItems: [
                URLQueryItem(name: "username", value: creds.username),
                URLQueryItem(name: "password", value: creds.password),
                URLQueryItem(name: "action", value: "get_live_streams"),
            ])

        let data = try await fetchData(from: url)

        guard !data.isEmpty else {
            throw PlaylistLoadingError.emptyPlaylist
        }

        let rawArray = try JSONDecoder().decode([SafeDecodable<XtreamStream>].self, from: data)
        return rawArray.compactMap(\.value)
    }

    private func xtreamStreamURL(baseURL: URL, creds: XtreamCredentials, streamID: String) -> URL? {
        guard !streamID.isEmpty else { return nil }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        let encodedComponents = ["live", creds.username, creds.password, "\(streamID).m3u8"]
            .compactMap(Self.percentEncodedPathComponent)
        guard encodedComponents.count == 4 else { return nil }
        let basePath = components?.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        components?.percentEncodedPath = "/" + ([basePath] + encodedComponents).filter { !$0.isEmpty }.joined(separator: "/")
        return components?.url
    }

    private func fetchData(from url: URL) async throws -> Data {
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

    private static func percentEncodedPathComponent(_ value: String) -> String? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode)
        {
            throw PlaylistLoadingError.invalidResponseStatus(httpResponse.statusCode)
        }
    }

    // MARK: - Helpers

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
private struct UniqueIdentities {
    private var counts: [String: Int] = [:]

    mutating func claim(_ identity: String) -> String {
        let count = counts[identity, default: 0]
        counts[identity] = count + 1
        return count == 0 ? identity : "\(identity)#\(count)"
    }
}

// MARK: - Safe Decoding

private struct SafeDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

// MARK: - Xtream API Models

struct XtreamCategory: Sendable {
    let categoryID: String
    let categoryName: String
}

extension XtreamCategory: Decodable {
    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        categoryID = try container.decodeFlexibleString(forKey: .categoryID)
        categoryName = try container.decodeFlexibleString(forKey: .categoryName)
    }
}

struct XtreamStream: Sendable {
    let streamID: String
    let name: String
    let streamIcon: String?
    let categoryID: String?
    let epgChannelID: String?
}

extension XtreamStream: Decodable {
    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case num
        case name
        case streamIcon = "stream_icon"
        case categoryID = "category_id"
        case epgChannelID = "epg_channel_id"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        streamID = (try? container.decodeFlexibleString(forKey: .streamID))
            ?? (try? container.decodeFlexibleString(forKey: .num))
            ?? ""
        name = (try? container.decodeFlexibleString(forKey: .name)) ?? "Unknown"
        streamIcon = try? container.decodeIfPresent(String.self, forKey: .streamIcon)
        categoryID = try? container.decodeFlexibleString(forKey: .categoryID)
        epgChannelID = try? container.decodeIfPresent(String.self, forKey: .epgChannelID)
    }
}

private extension KeyedDecodingContainer {
    func decodeFlexibleString(forKey key: Key) throws -> String {
        if let str = try? decode(String.self, forKey: key) {
            return str
        }
        if let int = try? decode(Int.self, forKey: key) {
            return String(int)
        }
        if let double = try? decode(Double.self, forKey: key) {
            return String(Int(double))
        }
        return try decode(String.self, forKey: key)
    }
}
