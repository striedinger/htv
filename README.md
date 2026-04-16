# IPTV App

A simple, high-performance IPTV player for loading and playing M3U playlists from external sources. Built with a focus on ease of use, clean UI, and native performance on Apple platforms.

## Features (MVP)
- Load any M3U playlist via URL or paste.
- Browse channels grouped by category, with titles and logos.
- Search and filter instantly.
- Play HLS streams with native player (iOS/tvOS) or hls.js (web).
- Favorites support.
- Auto-load last playlist.

See [PLAN.md](./PLAN.md) for full development plan, architecture, and roadmap.

## Tech Stack
- **Apple (iOS + tvOS)**: Swift + SwiftUI + AVPlayer + M3UKit
- **Web**: Next.js + TypeScript + Tailwind + hls.js

## Getting Started (Planned)
1. Clone the repo.
2. Open `IPTVApp.xcodeproj` in Xcode.
3. Build and run on simulator or device.
4. Enter a public M3U URL (e.g., from https://iptv-org.github.io/).

## Contributing
This is a personal project. Follow the plan in PLAN.md.

## License
MIT (or your choice)
