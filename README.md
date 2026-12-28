# HTV

A native IPTV player for iOS and tvOS. Load M3U playlists or Xtream Codes credentials, browse channels by group, and watch with full-screen playback — including TikTok-style vertical swiping between channels on iOS.

## Features

- **Multiple playlist sources** — M3U URL, Xtream Codes login, pasted M3U text, or built-in demo streams (with edit/rename support)
- **Channel browsing** — grouped by category with search, filtering, per-playlist favorite groups, Continue Watching, and Recently Watched
- **Favorites** — persisted across launches, with 1-tap heart buttons and swipe actions (iOS) or context menu (tvOS)
- **Effortless channel switching** — swipe vertically, tap the Liquid Glass **Channels** button, or long-press on iOS; use the native in-player channel guide overlay on tvOS
- **Native playback** — AVPlayerViewController with full system controls, PiP support (iOS), audio interruption handling, and automatic recovery with manual retry
- **Keyboard navigation** — full keyboard support on iOS: arrow keys, Escape to close, Cmd+N to add playlist, Cmd+R to refresh, Cmd+F to search
- **Offline resilience** — per-playlist encrypted cache and bounded logo cache load instantly; a clear Liquid Glass warning banner lets you keep watching saved channels when a source is unavailable
- **Localized in 6 languages** — English, Spanish, French, German, Portuguese (Brazil), and Simplified Chinese
- **Dark mode** — always-on dark theme with native Liquid Glass on both platforms

## Requirements

- **Xcode 26** (Swift 6.2 toolchain)
- macOS 26 or later
- iOS 26.0 / tvOS 26.0 deployment targets
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (only if regenerating the Xcode project)

## Getting Started

```bash
git clone https://github.com/striedinger/htv.git
cd htv
open HTV.xcodeproj
```

Select a scheme and destination, then **Cmd+R**:

| Scheme | Destination |
|---------|-------------|
| **HTViOS** | iPhone or iPad simulator |
| **HTVtvOS** | Apple TV simulator |

Dependencies (`M3UKit`, `Kingfisher`) resolve automatically via SPM on first build.

## Usage

1. Launch the app — a demo playlist with sample HLS streams loads by default.
2. Tap **Add Playlist** to add your own M3U URL, Xtream Codes login, or another demo playlist.
3. Select a group from the sidebar, then tap a channel to play.
4. On iOS, swipe up/down during playback to switch channels. On tvOS, use the Siri Remote swipe gestures.

**Example public playlists** ([iptv-org](https://github.com/iptv-org/iptv)):
```
https://iptv-org.github.io/iptv/countries/us.m3u
https://iptv-org.github.io/iptv/countries/ca.m3u
```

## Keyboard Shortcuts (iOS)

| Key | Action |
|-----|--------|
| **Cmd+N** | Add new playlist |
| **Cmd+R** | Refresh current playlist |
| **Cmd+F** | Focus search field |
| **Up/Down** | Previous/next channel (during playback) |
| **L** | Jump to live edge (during playback) |
| **Escape** | Close player |

## Running Tests

```bash
swift build --build-tests
```

Tests cover `PlaylistStore` (add, remove, cache restore, clear) and `PlayerViewModel` (channel navigation, next/previous, stop, position tracking). Note: `swift test` requires a macOS 26 runtime to execute.

## Project Structure

```
htv/
├── AppleApp/Sources/
│   ├── iOS/                    # iOS app entry point + assets
│   └── tvOS/                   # tvOS app entry point + assets
├── Sources/
│   ├── HTVCore/                # Platform-agnostic models, services, protocols
│   │   ├── Models/             # Channel, Playlist, PlaylistCache, Preferences
│   │   ├── Services/           # PlaylistStore, PlayerEngine, loaders, storage
│   │   └── Support/            # Sample data
│   └── HTVAppleApp/            # Shared SwiftUI layer (iOS + tvOS)
│       ├── Platform/           # AVPlayerEngine, EncryptedFileStoring, PlayerErrorBanner
│       ├── ViewModels/         # PlayerViewModel (+Diagnostics, +Recovery)
│       └── Views/
│           ├── Components/     # PlaylistSettingsView, SidebarSectionView, ChannelArtworkView, PrivacyPolicyView
│           └── Screens/        # HTVRootView, ChannelListView, GroupPickerView, PlayerScreen, iOSPlayerControllers, PlayerChannelGuideOverlay, TVChannelGuideViewController
├── Tests/HTVCoreTests/         # Swift Testing suite
├── Package.swift               # SPM manifest
├── project.yml                 # XcodeGen spec
└── HTV.xcodeproj/              # Generated Xcode project
```

## Regenerating the Xcode Project

```bash
brew install xcodegen   # one-time
xcodegen generate
```

## License

MIT
