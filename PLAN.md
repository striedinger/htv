# IPTV App Development Plan

## Overview
Build a tvOS-first, performant IPTV player app that loads M3U playlists from external sources (URLs or pasted content). Focus on:
- **Menus and navigation**: Grouped channels by category (`group-title`), searchable grid of titles with logos.
- **Playback**: High-quality HLS playback with Apple TV as the primary experience.
- **Platforms**: Primary: tvOS, shared iOS app. Secondary: Web companion for easy browser access.
- **Key principles**: Extremely simple UX, single dark theme, resilient behavior when refresh fails, and maximum performance.

We do **not** need offline downloads or full offline playback. We **do** want the app to fail softly: if a playlist has already been loaded successfully, the user should still be able to browse that last successful catalog even when the source is temporarily unavailable.

Target users who get playlists elsewhere and want a clean player without bloat.

## Product Priorities
1. **Apple TV first** — the tvOS experience drives the architecture and UI decisions.
2. **Very performant** — fast startup, smooth focus/navigation, and stable video playback.
3. **Extremely simple** — one polished dark theme, minimal settings, and easy playlist entry.
4. **Open source where it adds value** — playlist parsing, image loading, and web playback should lean on strong open-source libraries.
5. **Web support without compromising tvOS** — browser use should be easy, but not at the cost of Apple TV quality.


## Tech Stack Recommendation

### Recommended Architecture: Shared app shell with native Apple playback and a lightweight web client

The best balance of **multi-platform + performance** is:
- **Apple app**: Native Swift + SwiftUI for **tvOS and iOS** in one Xcode project.
- **Web app**: Separate React/Next.js client that mirrors the same product model and UX.
- **Shared contract**: Keep models, playlist behavior, filtering rules, and UI patterns aligned across both apps.

This is the most practical way to be multi-platform **without weakening Apple TV performance**.

### Why not a single codebase for everything?
A single React Native / ReNative / Flutter style codebase is possible, but for your priorities it is the wrong default:
- **tvOS is the primary platform**, and native Apple frameworks still give the best focus handling, playback integration, remote behavior, and polish.
- Video playback performance can still be good in cross-platform stacks, but the UI and platform integration layer gets more complex.
- A browser target usually needs a different playback implementation anyway.
- Simplicity matters more than maximum code sharing here.

So the recommendation is **shared Apple codebase + separate web client**, not a universal UI framework.

### Apple App: Native Swift + SwiftUI (tvOS + iOS)
- **Why?**
  - **Best Apple TV experience**: native focus engine, remote interactions, overlays, navigation, and system media integration.
  - **Very high performance**: hardware-accelerated playback, lightweight SwiftUI UI, and strong lazy-loading support.
  - **Simple maintenance**: one Apple project, one UI system, shared code between tvOS and iOS.
  - **Open-source friendly**: use focused open-source libraries where they help, while relying on Apple’s best-in-class media stack.

- **Recommended Core Libraries**:
  - `M3UKit` — parse M3U playlists and extract metadata like names, logos, groups, and IDs.
  - `Kingfisher` — image caching for channel logos.
  - `AVKit` / `AVFoundation` — default playback engine for HLS and standard Apple-compatible streams.
  - Optional fallback: `KSPlayer` if you decide you need broader stream compatibility beyond AVPlayer.

- **Playback recommendation**:
  - **Default**: start with `AVPlayer` / `AVPlayerViewController`.
  - **Optional advanced path**: integrate `KSPlayer` later if real-world playlists expose formats or edge cases AVPlayer struggles with.

This keeps the MVP clean and performant while leaving room for a stronger open-source player if needed.

### Open Source Video Player Recommendation
If you want to lean heavily into open source for playback, the strongest candidate is:
- `KSPlayer` — open source, supports iOS/tvOS, SwiftUI integration, HLS and broader media compatibility.

Important tradeoff:
- `KSPlayer` includes FFmpeg-based capabilities and is powerful, but it adds complexity and licensing considerations depending on how you use it.
- `AVPlayer` is still the safest default for Apple TV playback quality and system behavior.

**Recommended strategy**:
1. Use `AVPlayer` first.
2. Abstract playback behind a `PlayerEngine` interface.
3. Add `KSPlayer` later as an alternate engine only if needed.

That gives you open-source flexibility without prematurely making the app heavier.

### Web Version
- **Stack**: Next.js + TypeScript + Tailwind CSS + `hls.js`.
- **Why this stack?**
  - Fast and simple.
  - Excellent browser support for HLS via `hls.js`.
  - Easy to ship as a PWA.
  - Easy to keep visually aligned with the tvOS/iOS product.

### Multi-Platform Strategy Summary
- **tvOS + iOS**: one native SwiftUI project.
- **Web**: one lightweight React app.
- **Shared behavior**: same product decisions, same playlist semantics, similar navigation model.
- **Shared performance principle**: use the best native playback solution on each platform instead of forcing a single video abstraction everywhere.

This is the best way to stay multi-platform while keeping Apple TV first-class.

## App Architecture (Swift Version)

### High-Level Structure
- **Single Xcode project** with targets: `IPTVApp` (iOS), `IPTVAppTV` (tvOS). Share most SwiftUI views via conditional compilation or shared files.
- **Data Layer**:
  - `PlaylistParser` wrapper around M3UKit.
  - Models: `Channel` (id, name, url, logoURL?, group, etc.), `Playlist`.
  - Fetch: `URLSession` to load remote M3U, or paste text.
- **State Management**: Use `@Observable` classes (modern Swift 5.9+/6). Simple ViewModels for Playlist, Player, and cached playlist state.
- **Resilience / Soft Offline Behavior**:
  - Persist the last successfully parsed playlist locally.
  - If refresh fails, keep showing the last known channel catalog with a clear “source unavailable” message instead of a hard error screen.
  - Treat this as cache/fallback behavior, not true offline mode.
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
4. **Play**: Tap channel → full screen player. On Apple platforms use native playback first; keep the playback layer abstract so an open-source engine can be added later if needed.
5. **Favorites**: Heart icon on cards, separate group. Persisted.
6. **Simple Settings**: Change playlist URL, refresh, view stats (# channels).
7. **Cached Last Catalog**: If the source becomes unavailable, continue showing the last successful playlist load.
8. **Single Dark Theme**: No theming system.

**Out of Scope for MVP** (to keep simple):
- Multiple playlists management (add later).
- EPG (program guide) - complex, requires extra data.
- Recording, full offline downloads, advanced subtitles, DRM.
- Xtream Codes API (M3U is sufficient; can add later).
- Theming/customization beyond the single built-in dark theme.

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
- Single dark theme only.
- Large touch targets for tvOS remote.
- No clutter: Focus on content.
- Fast loading and smooth navigation even for larger playlists.

## Web Version Plan (Secondary)
- **Stack**: Next.js 15 (App Router), TypeScript, Tailwind, hls.js, lucide-react icons.
- **Structure**: Similar - sidebar groups, grid, modal or inline player (use `<video>` + hls.js).
- **Features**: Same MVP. Persist via localStorage.
- **Deployment**: Vercel/Netlify, PWA manifest for installable.
- **Why easy?** Modern React is simple; hls.js is drop-in for HLS.
- **Parity**: Match logos, groups exactly via same parsing logic (can share parser? or use m3u8-parser lib).

## Implementation Roadmap (Step-by-Step)

### Phase 1: Setup & Core
1. Create Xcode project: `IPTVApp` with iOS + tvOS targets.
2. Add dependencies: `M3UKit`, `Kingfisher`.
3. Define models: `Channel`, `Playlist`, `PlaylistCache`.
4. Implement `PlaylistLoader`: fetch URL, parse with M3UKit, cache the last successful result.
5. Build a tvOS-first shell with `NavigationSplitView` and sample channel data.

### Phase 2: Playlist Loading & Browsing
6. Add playlist URL entry and refresh flow.
7. Implement channel grid with logos, search, grouping, and favorites.
8. Persist playlist URL, favorites, and last successful catalog.
9. Add soft-failure states: if refresh fails, show cached data with an inline warning.
10. Test with real public M3U sources.

### Phase 3: Playback
11. Create a `PlayerEngine` abstraction.
12. Implement Apple playback with `AVPlayer` / `AVPlayerViewController`.
13. Wire channel selection into playback.
14. Validate real HLS streams and basic playback controls.
15. Decide whether any real playlist requires a secondary engine such as `KSPlayer`.

### Phase 4: tvOS Polish
16. Tune focus behavior, card sizing, and remote actions for Apple TV.
17. Improve loading, refresh, and error messaging.
18. Finalize the single dark theme UI.
19. Test on real Apple TV hardware.

### Phase 5: Web Version
20. Initialize Next.js app.
21. Implement matching playlist parsing and grouping behavior.
22. Build browser UI that mirrors the Apple app structure.
23. Integrate `hls.js` playback.
24. Persist local browser state for playlist URL, favorites, and cached last catalog.

### Phase 6: Release Preparation
25. Add refresh controls and basic stats.
26. Prepare app metadata and positioning around user-supplied playlists only.
27. Add screenshots and setup documentation.
28. Evaluate whether a second playback engine is truly needed.

## Potential Challenges & Solutions
- **Large Playlists (10k+ channels)**: M3UKit can handle large inputs; keep the UI lazy, group aggressively, and avoid rendering too many cards at once.
- **tvOS Focus/Navigation**: Native SwiftUI on tvOS is still the best fit here; test early on real Apple TV hardware.
- **Logo Images Fail/Broken**: Use placeholders and cache aggressively with Kingfisher.
- **Playlist Source Unavailable**: Keep the last successful catalog available and show a non-blocking warning.
- **HLS Variations**: Start with AVPlayer. If real-world sources expose compatibility gaps, add KSPlayer behind the playback abstraction.
- **Parsing Edge Cases**: M3UKit covers most needs; add a small normalization layer if provider metadata is inconsistent.
- **Web Performance**: Use hls.js and keep the browser UI simple.
- **Code Sharing Pressure**: Resist forcing a single UI codebase; share behavior and product rules instead.
- **App Review**: Clearly position the app as a user-supplied playlist player.

## Future Extensibility
- Multi-playlist support with SwiftData.
- EPG integration (add XMLTV parser).
- Xtream Codes login flow.
- Optional KSPlayer integration for broader stream compatibility.
- macOS target.
- Share extension for importing `.m3u` files.

## References & Inspiration
- M3UKit docs/examples.
- Apple sample: "AVFoundation" HLS playback.
- Open source: Look at https://github.com/asolanki-in/ProFlix (SwiftUI starter), https://github.com/qvcloud/QvPlayer (tvOS focused), https://github.com/yattee/yattee (high-quality SwiftUI player patterns).
- HLS testing: Use Apple's sample streams or public IPTV lists.
- Web: hls.js GitHub examples.

## Progress Tracker

### Phase 1: Setup & Core
- [x] Xcode project with iOS + tvOS targets (project.yml + xcodegen)
- [x] Swift package with `M3UKit` and `Kingfisher`
- [x] Models: `Channel`, `Playlist`, `PlaylistCache`, `PlaylistPreferences`
- [x] `RemotePlaylistLoader` (demo / remote URL / pasted text)
- [x] tvOS-first shell with `NavigationSplitView` and sample data

### Phase 2: Playlist Loading & Browsing
- [x] Playlist URL entry and refresh flow
- [x] Channel grid with logos, grouping, favorites
- [x] Persistence via `UserDefaults` (preferences) + JSON file (catalog cache)
- [x] Soft-failure: keep cached catalog + inline warning when refresh fails
- [x] Verified against real public M3U sources (see `PlaylistStoreTests`)

### Phase 3: Playback
- [x] `PlayerEngine` abstraction
- [x] `AVPlayerEngine` + `PlayerViewModel` + `PlayerScreen`
- [x] Wire channel selection into playback
- [x] Basic HLS validation via public streams
- [ ] Decide if a secondary engine (e.g. `KSPlayer`) is required

### Phase 4: tvOS Polish
- [x] Single dark theme applied across iOS + tvOS
- [x] Focus-friendly card layout and sidebar
- [x] tvOS search field (in addition to iOS `.searchable`)
- [x] Clear cache action + channel/group stats in toolbar
- [ ] Real Apple TV hardware testing

### Phase 5: Web Version
- [ ] Not started

### Phase 6: Release Preparation
- [ ] Not started

## Next Steps for You
1. Review this plan. Any changes (e.g., prefer single RN codebase despite tradeoffs)?
2. I can scaffold the Xcode project structure, generate initial code files, or start implementing Phase 1.
3. Decide on repo init (git), or add AGENTS.md for future AI help.
4. For images/icons, we can generate simple ones.

This plan prioritizes your requirements: performant (native), simple (minimal features, clean UI), Apple-first with web easy.

Let's build it step by step!
