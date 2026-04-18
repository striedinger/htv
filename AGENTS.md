# AGENTS.md

## Project Overview

HTV is a native IPTV player for iOS and tvOS built with Swift 6.2, SwiftUI, and AVKit. It loads M3U playlists and Xtream Codes sources, displays channels grouped by category, and plays HLS streams via AVPlayerViewController.

## Architecture

### Package structure

The project uses a local Swift Package (`Package.swift`) with two library targets consumed by two Xcode app targets (defined in `project.yml` via XcodeGen):

- **HTVCore** — platform-agnostic models, services, and protocols. No UIKit/SwiftUI imports. Depends on `M3UKit` for M3U parsing.
- **HTVAppleShared** — shared SwiftUI views, view models, and the AVPlayer engine. Used by both the iOS and tvOS app targets. Depends on `HTVCore` and `Kingfisher` (image loading).
- **HTViOS** / **HTVtvOS** — thin app entry points in `AppleApp/Sources/{iOS,tvOS}/`. Each contains only `@main App` struct, `Info.plist`, and asset catalog.

### Key types

| Type | Location | Role |
|------|----------|------|
| `PlaylistStore` | `HTVCore/Services/` | Central data store. Manages playlists, sources, favorites, caching, and preferences. `@Observable`. |
| `PlayerViewModel` | `HTVAppleApp/ViewModels/` | Controls playback state: current channel, channel list, next/previous navigation, error handling. `@Observable`. |
| `AVPlayerEngine` | `HTVAppleApp/Platform/` | Concrete `PlayerEngine` implementation wrapping `AVPlayer`. |
| `HTVRootView` | `HTVAppleApp/Views/Screens/` | Root SwiftUI view. Owns the `NavigationStack`, playlist settings presentation, and player presentation. |
| `ChannelListView` | `HTVAppleApp/Views/Screens/ChannelGridView.swift` | Channel list with search, pagination, favorites. Note: file is named `ChannelGridView.swift` but the type is `ChannelListView`. |
| `PlayerScreen.swift` | `HTVAppleApp/Views/Screens/` | Contains all player-related UIKit code: `TVPlayerPresenter` (tvOS), `NativePlayerPresenter` + `KeyboardPlayerVC` + `ChannelSwipeContainerVC` (iOS). |

### Data flow

```
User taps channel → HTVRootView → PlayerViewModel.play(channel, in: filteredList)
                                    → AVPlayerEngine.play(channel)
                                    → isPresentingPlayer = true
                                    → SwiftUI presents player
```

## Platform Conventions

### iOS vs tvOS

Code is shared via `HTVAppleShared`. Platform differences are handled with `#if os(tvOS)` / `#if os(iOS)`. Follow these patterns:

- **Presentation**: iOS uses `.sheet` for modals. tvOS uses `.navigationDestination` (push within the NavigationStack). Never use `.sheet` or `.fullScreenCover` for forms on tvOS.
- **Search**: iOS uses `.searchable()` on `List`. tvOS uses an inline `TextField` row inside the `List` (`.searchable` on tvOS hides list content until interaction).
- **Picker style**: iOS uses `.segmented`. tvOS uses `.inline`.
- **List style**: iOS uses `.sidebar`. tvOS uses `.grouped`.
- **Player**: iOS uses `ChannelSwipeContainerVC` wrapping `KeyboardPlayerVC` (TikTok-style swipe). tvOS uses `TVPlayerPresenter` with `AutoShowControlsPlayerVC` (swipe gestures on Siri Remote).
- **Focus**: tvOS buttons in lists get native focus automatically. Don't add `.buttonStyle(.plain)` or `.focusEffectDisabled()` on tvOS — this strips the native focus highlight.
- **Keyboard shortcuts**: Use `.keyboardShortcut()` on iOS only (unavailable on tvOS). Guard with `#if os(iOS)`.

### When adding a new view

1. Put shared views in `Sources/HTVAppleApp/Views/`.
2. Use `#if os(tvOS)` / `#else` only when the platform genuinely needs different behavior.
3. Prefer a single unified view with minimal platform conditionals over separate iOS/tvOS implementations.
4. Add `.focusable()` to all `Button` items in `List` on iOS for keyboard navigation.

## Build & Test

```bash
# Generate Xcode project (after modifying project.yml)
xcodegen generate

# Build iOS
xcodebuild build -scheme HTViOS -destination 'generic/platform=iOS Simulator' -quiet

# Build tvOS
xcodebuild build -scheme HTVtvOS -destination 'platform=tvOS Simulator,name=Apple TV' -quiet

# Build tests (requires macOS 26 runtime to execute)
swift build --build-tests
```

Always build BOTH schemes before committing. A change that compiles on iOS may fail on tvOS due to API availability or missing `#if` guards.

## Code Style

- **Swift 6 strict concurrency**. All UI code is `@MainActor`. Use `@Observable` (not `ObservableObject`).
- **No comments** unless the WHY is non-obvious. Don't add doc comments, `// MARK:` for trivial sections, or comments that restate the code.
- **SwiftLint** config in `.swiftlint.yml`. Max line length: 150. Max file length: 500 (warning).
- **SwiftFormat** config in `.swiftformat`. 4-space indent, before-first wrapping.
- **No speculative abstractions**. Don't create protocols, helpers, or wrappers for things used once.
- **No backward-compatibility shims**. If something is unused, delete it.

## Common Pitfalls

1. **Don't use `.searchable()` on tvOS for content lists** — it hides the list until the user interacts with the search field. Use an inline `TextField` inside the `List` instead.
2. **Don't use `.sheet` or `.fullScreenCover` for forms on tvOS** — push via `.navigationDestination` within the existing `NavigationStack`.
3. **Don't call `PlayerViewModel.stop()` synchronously from UIKit event handlers** — this triggers SwiftUI re-evaluation re-entrantly. Instead, call `dismiss(animated: true)` and let the `onDismissed` callback handle cleanup.
4. **Don't put multiple `.fullScreenCover` modifiers on the same view on tvOS** — they conflict. Use one `.fullScreenCover` (for the player) and navigation push for everything else.
5. **Always pass the filtered channel list to `PlayerViewModel.play()`** — not the full playlist. This ensures TikTok-style swiping stays within the user's current view (group, favorites, search results).
6. **Guard platform-specific APIs** — `.keyboardShortcut()`, `.navigationBarTitleDisplayMode()`, `.textInputAutocapitalization()`, `.keyboardType()` are iOS-only. Wrap in `#if os(iOS)`.

## CI

GitHub Actions workflow in `.github/workflows/ci.yml` runs on every push/PR to `master`:
- **SwiftLint** — `swiftlint lint --strict`
- **SwiftFormat** — `swiftformat --lint .`
- **Build** — both iOS and tvOS schemes
- **Tests** — `swift test` (requires Xcode 26 runner)
