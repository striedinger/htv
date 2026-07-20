# App Store Release Checklist

## Review notes

- HTV is a general-purpose media player. It does not sell, provide, or index IPTV services.
- Users enter playlist URLs or credentials for services they are independently authorized to access.
- The bundled demo contains openly published technical test streams and is only for demonstrating playback.
- The app permits arbitrary HTTP loads because many user-configured IPTV servers and local-network devices do not support HTTPS. Connections are made only to destinations explicitly configured by the user or referenced by those playlists.
- Playlist credentials and cached URLs are encrypted with AES-GCM. The encryption key is stored in the device Keychain and is not synchronized.

## Submission tasks

- Publish the privacy policy on the product website and add its URL to App Store Connect.
- Add the support URL and developer contact details to App Store Connect.
- Confirm permission to redistribute every bundled demo stream or replace it with developer-owned media.
- Include working HTTPS review credentials if App Review needs to exercise Xtream functionality.
- Complete the App Privacy questionnaire consistently with the bundled privacy manifest.
- Explain the `NSAllowsArbitraryLoads` exception using the review note above.
- Test playback, background audio, Picture in Picture, focus, and remote controls on physical iPhone, iPad, and Apple TV hardware.
- Confirm that iOS 26 and tvOS 26 are intentional minimum deployment targets.
