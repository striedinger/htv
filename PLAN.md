# IPTV App Development Plan

## Overview
Build a simple, performant IPTV player app that loads M3U playlists from external sources (URLs or pasted content). Focus on:
- **Menus and navigation**: Grouped channels by category (group-title), searchable grid of titles with logos.
- **Playback**: High-quality HLS streaming using native players.
- **Platforms**: Primary: iOS and tvOS (Apple TV). Secondary: Web (easy to use via browser/PWA).
- **Key principles**: Extremely simple UX (minimal taps, auto-load last playlist), maximum performance (native code, lazy loading, hardware decoding).

Target users who get playlists elsewhere (e.g., from providers, iptv-org, etc.) and want a clean player without bloat.

## Tech Stack Recommendation

### Primary: Native Swift + SwiftUI (iOS + tvOS)
- **Why?**
  - **Performance**: Best possible. Uses AVPlayer/AVKit for hardware-accelerated HLS playback, zero overhead. SwiftUI is efficient with lazy containers.
  - **Simplicity**: SwiftUI's declarative syntax makes UI code short and readable. Focus engine on tvOS is native.
  - **Apple integration**: Perfect Siri Remote, AirPlay, Picture-in-Picture, background audio, metadata for Now Playing.
  - **M3U support**: M3UKit library works great on both platforms.
  - **Shared codebase**: 95%+ code shared between iOS and tvOS targets in one Xcode project.

- **Core Libraries**:
  - `M3UKit` (https://github.com/omaralbeik/M3UKit) - Parse M3U, extract tvg-id, tvg-name, tvg-logo, group-title, etc. Classifies live/series/movie.
  - `AVKit` / `AVFoundation` - Native player.
  - Optional: `Kingfisher` for fast image caching of logos (or just SwiftUI AsyncImage for simplicity).
  - `SwiftData` or `UserDefaults` for persistence.

- **Minimum versions**: iOS 17+, tvOS 17+ (for modern SwiftUI, Observation framework).

### Web Version
- **Separate implementation**: Next.js (React) + TypeScript + Tailwind CSS + hls.js (or video.js).
  - Why separate? Keeps Apple app ultra-performant and simple. Web stack is also simple and fast for this use case.
  - **Why not single codebase?** React Native + tvOS fork + web is possible but adds complexity/setup overhead, slightly lower video performance, and more maintenance. For "extremely simple", native wins for primary platforms.
  - Web app can mirror the same UX: sidebar groups, channel grid with images, HLS player.
  - Deploy as PWA for "app-like" feel on mobile browsers too.
  - Alternative if wanting unified later: ReNative or React Native, but start separate.

**Rationale for dual-stack**: Prioritizes performance/simplicity on Apple devices (where video quality matters most for TV viewing). Web is "easy to use" via any browser. Total dev effort is low because both are straightforward stacks.

## App Architecture (Swift Version)

### High-Level Structure
- **Single Xcode project** with targets: `IPTVApp` (iOS), `IPTVAppTV` (tvOS). Share most SwiftUI views via conditional compilation or shared files.
- **Data Layer**:
  - `PlaylistParser` wrapper around M3UKit.
  - Models: `Channel` (id, name, url, logoURL?, group, etc.), `Playlist`.
  - Fetch: `URLSession` to load remote M3U, or paste text.
- **State Management**: Use `@Observable` classes (modern Swift 5.9+/6). Simple ViewModels for Playlist, Player.
- **UI Layer**:
  - Root: `ContentView` with `NavigationSplitView` (sidebar + main grid). On tvOS, adapts well to focus.
  - Sidebar: List of groups (All, Favorites, then dynamic groups from playlist). Simple, tappable.
  - Main: Searchable `LazyVGrid` of channel cards. Each card: AsyncImage(logo) + title. Tappable to play.
  - Player: Full-screen `VideoPlayer` or `AVPlayerViewController` wrapper (better controls on tvOS). Overlay minimal info.
  - Settings: Simple sheet for playlist URL input, clear cache, about.
- **Navigation**: Deep link friendly? Simple for now.
- **Error Handling**: Basic alerts for bad URLs, network issues. Graceful fallback.
- **Performance Optimizations**:
  - Lazy grids and lists.
  - Image loading with placeholders.
  - Parse in background.
  - Player: Use `AVPlayerItem` with observers for buffering status if needed.
  - Avoid heavy animations; keep buttery on Apple TV.

### Key Files (Proposed)
```
IPTVApp/
├── IPTVApp.swift (App entry, @main)
├── Models/
│   ├── Channel.swift
│   └── Playlist.swift
├── Services/
│   ├── PlaylistLoader.swift
│   └── PlayerManager.swift
├── ViewModels/
│   ├── PlaylistViewModel.swift
│   └── PlayerViewModel.swift
├── Views/
│   ├── ContentView.swift
│   ├── ChannelGridView.swift
│   ├── ChannelCard.swift
│   ├── PlayerView.swift
│   └── SettingsView.swift
├── Utilities/
│   └── M3UParser.swift (wrapper)
└── Resources/ (assets, etc.)
```

tvOS target shares Views/ and most logic; minor diffs for layout (e.g., larger fonts, no pinch gestures).

## MVP Features (Keep Extremely Simple)
1. **Load Playlist**: Text field or URL paste on first launch / settings. Supports remote HTTP M3U. Auto-load last used on launch.
2. **Browse**: Grouped by `group-title` (or "Ungrouped"). Grid view with channel name + logo (if present in playlist).
3. **Search**: Instant filter across all channels.
4. **Play**: Tap channel → full screen native player. Supports HLS (most IPTV), basic controls, AirPlay.
5. **Favorites**: Heart icon on cards, separate group. Persisted.
6. **Simple Settings**: Change playlist URL, refresh, view stats (# channels).
7. **Resume/History**: Auto-remember last played channel? Optional for MVP.

**Out of Scope for MVP** (to keep simple):
- Multiple playlists management (add later).
- EPG (program guide) - complex, requires extra data.
- Recording, casting beyond AirPlay, subtitles advanced, DRM.
- Xtream Codes API (M3U is sufficient; can add later).
- Theming/customization.

**Nice-to-Haves Later**:
- Series/Movies grouping if playlist classifies them.
- Keyboard shortcuts on tvOS/iPad.
- Share playlist links.
- Offline? No, streaming focused.

## UI/UX Flow (Simple by Design)
1. Launch → If no playlist: "Enter M3U URL" prompt (big, centered). Else: Load last + show grid.
2. Sidebar (left, collapsible on iPhone): Groups list. "All Channels", "Favorites", then categories (News, Sports...).
3. Main area: Search bar top. Scrollable grid of cards (logo large on tvOS, smaller on iOS; title below).
4. Tap card → Player full screen. Swipe down or remote menu to exit.
5. Long press or menu on card: Add to favorites, copy URL.
6. Top bar: Playlist name or "IPTV", refresh button, settings gear.

**Design Principles**:
- Dark theme by default (media apps).
- Large touch targets for tvOS remote.
- No clutter: Focus on content.
- Fast: <1s to load typical 100-1000 channel playlist.

## Web Version Plan (Secondary)
- **Stack**: Next.js 15 (App Router), TypeScript, Tailwind, hls.js, lucide-react icons.
- **Structure**: Similar - sidebar groups, grid, modal or inline player (use `<video>` + hls.js).
- **Features**: Same MVP. Persist via localStorage.
- **Deployment**: Vercel/Netlify, PWA manifest for installable.
- **Why easy?** Modern React is simple; hls.js is drop-in for HLS.
- **Parity**: Match logos, groups exactly via same parsing logic (can share parser? or use m3u8-parser lib).

## Implementation Roadmap (Step-by-Step)

### Phase 1: Setup & Core (1-2 days)
1. Create Xcode project: "IPTVApp" with iOS + tvOS targets. Enable SwiftUI, SwiftData if used.
2. Add SPM dependencies: M3UKit, (Kingfisher optional).
3. Define models: Channel, Playlist.
4. Implement `PlaylistLoader`: Fetch URL, parse with M3UKit, handle errors.
5. Basic UI: NavigationSplitView with hardcoded groups + sample channels. Test on simulator.

### Phase 2: Playlist Loading & Browsing (2-3 days)
6. Integrate real parser. Support URL input in Settings sheet.
7. Implement ChannelGridView with LazyVGrid, AsyncImage for logos, search .searchable.
8. Group channels by group-title. Add "All" and "Favorites".
9. Persistence: Save playlist URL + favorites in @AppStorage or UserDefaults.
10. Test with real public M3U (e.g., from iptv-org.github.io).

### Phase 3: Playback (1-2 days)
11. Create PlayerView: Use VideoPlayer(player:) for iOS simplicity; wrap AVPlayerViewController for tvOS (better UX).
12. Handle play/pause, show channel name overlay.
13. Add basic buffering indicator if needed.
14. Wire from grid tap. Test live HLS streams.

### Phase 4: Polish & tvOS Specific (1 day)
15. Favorites toggle, persisted.
16. tvOS: Ensure focusable cards, appropriate sizes, remote menu actions.
17. Error states, loading spinners.
18. Launch screen, icons (simple).
19. Build and test on real devices if possible.

### Phase 5: Web Version (Parallel or after, 2-3 days)
20. Init Next.js project.
21. Implement M3U fetch/parse (use `m3u8-parser` or simple JS).
22. Replicate UI with React components.
23. Integrate hls.js player.
24. Deploy and test.

### Phase 6: Extras & Release
25. Add refresh, stats.
26. App Store prep? (Note: IPTV apps sometimes rejected if promoting paid illegal; keep neutral, user-supplied playlists).
27. GitHub repo, README with screenshots.
28. Optional: Add support for more metadata.

**Total MVP Estimate**: 5-7 days for functional Apple app, +3 for web.

## Potential Challenges & Solutions
- **Large Playlists (10k+ channels)**: M3UKit handles it; use pagination or virtual lists if slow. Group filtering helps.
- **tvOS Focus/Navigation**: SwiftUI handles most; test with simulator. Use `.focusable()`.
- **Logo Images Fail/Broken**: Use placeholder (channel initial or generic TV icon). Kingfisher has retry.
- **HLS Variations**: Some streams need headers/cookies? AVPlayer handles most; for advanced, consider KSPlayer lib later.
- **Parsing Edge Cases**: Different #EXT tags. M3UKit is robust; add fallback regex if needed.
- **Web Performance**: hls.js is good, but test low-latency. Use adaptive.
- **Code Sharing**: For web/Apple, no direct, but models can be documented for parity.
- **App Review**: Document "loads user-provided playlists only".

## Future Extensibility
- Multi-playlist support with SwiftData.
- EPG integration (add XMLTV parser).
- Xtream Codes login flow.
- Custom player with KSPlayer for more formats/subtitles.
- macOS target (easy add).
- Share extension for importing .m3u files.
- Theming or light mode.

## References & Inspiration
- M3UKit docs/examples.
- Apple sample: "AVFoundation" HLS playback.
- Open source: Look at https://github.com/asolanki-in/ProFlix (SwiftUI starter), https://github.com/qvcloud/QvPlayer (tvOS focused), https://github.com/yattee/yattee (high-quality SwiftUI player patterns).
- HLS testing: Use Apple's sample streams or public IPTV lists.
- Web: hls.js GitHub examples.

## Next Steps for You
1. Review this plan. Any changes (e.g., prefer single RN codebase despite tradeoffs)?
2. I can scaffold the Xcode project structure, generate initial code files, or start implementing Phase 1.
3. Decide on repo init (git), or add AGENTS.md for future AI help.
4. For images/icons, we can generate simple ones.

This plan prioritizes your requirements: performant (native), simple (minimal features, clean UI), Apple-first with web easy.

Let's build it step by step!
