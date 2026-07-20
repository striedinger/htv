import SwiftUI

struct PrivacyPolicyView: View {
    var body: some View {
        List {
            Section("Data Stored on This Device") {
                Text(
                    "HTV stores playlists, favorites, viewing history, and provider credentials only on this device. " +
                        "Playlist data is encrypted, and its encryption key is protected by the system Keychain."
                )
            }

            Section("Network Access") {
                Text(
                    "HTV connects directly to playlist and streaming providers selected by you. Those providers receive the information " +
                        "required for the request, including your IP address and any credentials you supplied. HTV does not operate a proxy service."
                )
            }

            Section("Collection and Tracking") {
                Text(
                    "The developer does not collect, sell, or use your data for tracking or advertising. " +
                        "HTV contains no analytics or advertising SDKs."
                )
            }

            Section("Your Choices") {
                Text(
                    "Use Delete All Data in Settings to remove playlists, credentials, favorites, viewing history, " +
                        "and cached artwork from this device."
                )
            }

            Section("Content") {
                Text("Only access streams and services that you are authorized to use. HTV does not provide or endorse third-party IPTV services.")
            }

            Section("Contact") {
                Text("For privacy or support requests, use the developer contact information on HTV’s App Store listing.")
            }
        }
        .navigationTitle("Privacy")
    }
}
