import SwiftUI

struct PrivacyPolicyView: View {
    var body: some View {
        List {
            Section(appLocalized("Data Stored on This Device")) {
                Text(appLocalized("privacy.body.device"))
            }

            Section(appLocalized("Network Access")) {
                Text(appLocalized("privacy.body.network"))
            }

            Section(appLocalized("Collection and Tracking")) {
                Text(appLocalized("privacy.body.tracking"))
            }

            Section(appLocalized("Your Choices")) {
                Text(appLocalized("privacy.body.choices"))
            }

            Section(appLocalized("Content")) {
                Text(appLocalized("privacy.body.content"))
            }

            Section(appLocalized("Contact")) {
                Text(appLocalized("privacy.body.contact"))
            }
        }
        .htvAmbientListBackground()
        .navigationTitle(appLocalized("Privacy"))
    }
}
