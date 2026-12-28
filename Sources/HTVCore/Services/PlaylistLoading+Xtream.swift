import Foundation

extension RemotePlaylistLoader {
    func loadXtreamPlaylist(from source: PlaylistSource) async throws -> Playlist {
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

    private static func percentEncodedPathComponent(_ value: String) -> String? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)
    }
}

private struct SafeDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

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
