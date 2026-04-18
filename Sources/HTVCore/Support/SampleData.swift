import Foundation

public extension Playlist {
    static let sample = Playlist(
        title: "Demo Playlist",
        source: .demo,
        channels: [
            Channel(
                name: "World News",
                streamURL: URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/111827/FFFFFF?text=News"),
                groupTitle: "News"
            ),
            Channel(
                name: "Global Sports",
                streamURL: URL(string: "https://test-streams.mux.dev/test_001/stream.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/1D4ED8/FFFFFF?text=Sports"),
                groupTitle: "Sports"
            ),
            Channel(
                name: "Cinema One",
                streamURL: URL(string: "https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/7C3AED/FFFFFF?text=Movie"),
                groupTitle: "Movies"
            ),
            Channel(
                name: "Kids Planet",
                streamURL: URL(string: "https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/DB2777/FFFFFF?text=Kids"),
                groupTitle: "Kids"
            ),
            Channel(
                name: "Documentary HD",
                streamURL: URL(string: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/059669/FFFFFF?text=Docs"),
                groupTitle: "Documentary"
            ),
            Channel(
                name: "Late Night Live",
                streamURL: URL(string: "https://mojen.blob.core.windows.net/publicfiles/Media/dolby-streams/master.m3u8")!,
                logoURL: URL(string: "https://placehold.co/300x300/F59E0B/111827?text=Live"),
                groupTitle: "Entertainment"
            )
        ]
    )
}
