# App Store Release Checklist

## Review notes

- HTV is a general-purpose media player. It does not sell, provide, or index IPTV services.
- Users enter playlist URLs or credentials for services they are independently authorized to access.
- The bundled demo contains openly published technical test streams and is only for demonstrating playback.
- The app permits arbitrary HTTP loads because many user-configured IPTV servers and local-network devices do not support HTTPS. Connections are made only to destinations explicitly configured by the user or referenced by those playlists.
- Playlist credentials and cached URLs are encrypted with AES-GCM. The encryption key is stored in the device Keychain and is not synchronized.

## Submission tasks

- Enable GitHub Pages from `main` / `/docs`, then add `https://striedinger.github.io/htv/privacy.html` (Privacy Policy URL) and `https://striedinger.github.io/htv/support.html` (Support URL) in App Store Connect.
- Set your Apple Developer Team (`DEVELOPMENT_TEAM`) in Xcode for both `HTViOS` and `HTVtvOS` (both now share `com.hstriedinger.htv` for Universal Purchase).
- Confirm permission to redistribute every bundled demo stream or replace it with developer-owned media.
- Include working HTTPS review credentials if App Review needs to exercise Xtream functionality.
- Complete the App Privacy questionnaire ("Data Not Collected") consistently with the bundled privacy manifest.
- Explain the `NSAllowsArbitraryLoads` exception using the review note above.
- Test playback, background audio, Picture in Picture, focus, and remote controls on physical iPhone, iPad, and Apple TV hardware.
- Confirm that iOS 26 and tvOS 26 are intentional minimum deployment targets.
