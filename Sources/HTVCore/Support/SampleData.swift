import Foundation

public extension Playlist {
    static let sample = Playlist(
        title: "Demo Playlist",
        source: .demo,
        channels: [
            Channel(
                name: "World News",
                streamURL: sampleURL("https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8"),
                groupTitle: "News"
            ),
            Channel(
                name: "Global Sports",
                streamURL: sampleURL("https://test-streams.mux.dev/test_001/stream.m3u8"),
                groupTitle: "Sports"
            ),
            Channel(
                name: "Cinema One",
                streamURL: sampleURL("https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8"),
                groupTitle: "Movies"
            ),
            Channel(
                name: "Kids Planet",
                streamURL: sampleURL("https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8"),
                groupTitle: "Kids"
            ),
            Channel(
                name: "Documentary HD",
                streamURL: sampleURL("https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8"),
                groupTitle: "Documentary"
            ),
            Channel(
                name: "Late Night Live",
                streamURL: sampleURL("https://mojen.blob.core.windows.net/publicfiles/Media/dolby-streams/master.m3u8"),
                groupTitle: "Entertainment"
            ),
        ]
    )
}

private func sampleURL(_ value: String) -> URL {
    guard let url = URL(string: value) else {
        preconditionFailure("Invalid sample URL")
    }
    return url
}
