import Foundation
@testable import HTVCore
import Testing

@Suite("PlaylistLoader")
struct PlaylistLoaderTests {
    @Test("remote loader parses deterministically without public network access")
    func remoteLoaderParsesLocalResponse() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaylistURLProtocol.self]
        let loader = RemotePlaylistLoader(session: URLSession(configuration: configuration))
        let source = PlaylistSource.remote(Self.url("https://example.com/channels.m3u"))
        let first = try await loader.loadPlaylist(from: source)
        let second = try await loader.loadPlaylist(from: source)

        #expect(first.channels.count == 2)
        #expect(first.channels.map(\.id) == second.channels.map(\.id))
        #expect(first.channels.contains { $0.streamURL.absoluteString.contains("m3u8") })
    }

    @Test("repeated tvg-ids and URLs still produce unique, stable channel IDs")
    func duplicateIdentitiesProduceUniqueIDs() async throws {
        let loader = RemotePlaylistLoader(session: Self.routedSession())
        let source = PlaylistSource.remote(Self.url("https://example.com/duplicates.m3u"))

        let first = try await loader.loadPlaylist(from: source)
        let second = try await loader.loadPlaylist(from: source)

        #expect(first.channels.count == 4)
        #expect(Set(first.channels.map(\.id)).count == 4)
        #expect(first.channels.map(\.id) == second.channels.map(\.id))
    }

    @Test("xtream loader tolerates duplicate and malformed categories")
    func xtreamToleratesDuplicateCategories() async throws {
        let loader = RemotePlaylistLoader(session: Self.routedSession())
        let source = PlaylistSource.xtream(XtreamCredentials(server: "example.com", username: "user", password: "pass"))

        let playlist = try await loader.loadPlaylist(from: source)

        #expect(playlist.channels.count == 2)
        #expect(playlist.groupSummaries.map(\.title) == ["News", "Sports"])
        #expect(playlist.channels.allSatisfy { $0.streamURL.path.hasPrefix("/live/user/pass/") })
    }

    @Test("pasted M3U extracts #EXTVLCOPT headers and strips BOM")
    func pastedPlaylistExtractsVLCHeadersAndStripsBOM() async throws {
        let content = """
        \u{FEFF}#EXTM3U
        #EXTINF:-1 group-title="News",Morning News
        #EXTVLCOPT:http-user-agent=CustomAgent/1.0
        #EXTVLCOPT:http-referrer=https://ref.example.com
        https://example.com/morning.m3u8
        """
        let loader = RemotePlaylistLoader()
        let playlist = try await loader.loadPlaylist(from: .pasted(content))

        #expect(playlist.channels.count == 1)
        #expect(playlist.channels[0].httpHeaders["User-Agent"] == "CustomAgent/1.0")
        #expect(playlist.channels[0].httpHeaders["Referer"] == "https://ref.example.com")
    }

    @Test("loader rejects invalid sources and non-2xx HTTP status")
    func loaderRejectsInvalidInputs() async {
        let loader = RemotePlaylistLoader(session: Self.routedSession())

        await #expect(throws: PlaylistLoadingError.invalidSource) {
            _ = try await loader.loadPlaylist(from: .pasted("   "))
        }

        await #expect(throws: PlaylistLoadingError.invalidResponseStatus(404)) {
            _ = try await loader.loadPlaylist(from: .remote(Self.url("https://example.com/missing.m3u")))
        }
    }

    private static func routedSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RoutedURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static func url(_ value: String) -> URL {
        guard let url = URL(string: value) else {
            preconditionFailure("Invalid test URL")
        }
        return url
    }
}

private final class PlaylistURLProtocol: URLProtocol, @unchecked Sendable {
    private static let playlist = Data("""
    #EXTM3U
    #EXTINF:-1 tvg-id="news" group-title="News",News One
    https://example.com/news.m3u8
    #EXTINF:-1 tvg-id="sports" group-title="Sports",Sports One
    https://example.com/sports.m3u8
    """.utf8)

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.playlist)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class RoutedURLProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let statusCode = url.path.contains("missing") ? 404 : 200
        guard let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body(for: url).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(for url: URL) -> String {
        let action = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "action" }?.value
        switch action {
        case "get_live_categories":
            return """
            [{"category_id": "1", "category_name": "News"},
             {"category_id": 1, "category_name": "News Duplicate"},
             {"category_id": "2", "category_name": "Sports"},
             {"unexpected": true}]
            """
        case "get_live_streams":
            return """
            [{"stream_id": 10, "name": "News One", "category_id": "1"},
             {"stream_id": "11", "name": "Sports One", "category_id": 2},
             {"name": "Broken"}]
            """
        default:
            return """
            #EXTM3U
            #EXTINF:-1 tvg-id="news" group-title="News",News HD
            https://example.com/news-hd.m3u8
            #EXTINF:-1 tvg-id="news" group-title="News",News SD
            https://example.com/news-sd.m3u8
            #EXTINF:-1 group-title="Sports",Sports
            https://example.com/sports.m3u8
            #EXTINF:-1 group-title="Sports",Sports Backup
            https://example.com/sports.m3u8
            """
        }
    }
}
