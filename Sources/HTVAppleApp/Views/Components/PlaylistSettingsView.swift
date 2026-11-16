import HTVCore
import Kingfisher
import SwiftUI

public struct PlaylistSettingsView: View {
    @Bindable private var store: PlaylistStore
    @Environment(\.dismiss) private var dismiss

    @State private var sourceTab: PlaylistSourceKind = .remote
    @State private var customName = ""
    @State private var m3uInput = ""
    @State private var xtreamServer = ""
    @State private var xtreamUsername = ""
    @State private var xtreamPassword = ""
    @State private var isAdding = false
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false

    public init(store: PlaylistStore) {
        self.store = store
    }

    public var body: some View {
        #if os(tvOS)
            settingsForm
                .navigationTitle("Add Playlist")
                .preferredColorScheme(.dark)
        #else
            NavigationStack {
                settingsForm
                    .navigationTitle("Add Playlist")
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .cancel) { dismiss() }
                        }
                    }
            }
            .interactiveDismissDisabled(isAdding)
            .preferredColorScheme(.dark)
        #endif
    }

    private var settingsForm: some View {
        Form {
            Section {
                Picker(selection: $sourceTab) {
                    Label("M3U URL", systemImage: "link").tag(PlaylistSourceKind.remote)
                    Label("Xtream Codes", systemImage: "server.rack").tag(PlaylistSourceKind.xtream)
                    Label("Demo", systemImage: "play.rectangle").tag(PlaylistSourceKind.demo)
                } label: {
                    Label("Source Type", systemImage: "list.bullet.rectangle")
                }
                #if os(tvOS)
                .pickerStyle(.inline)
                #else
                .pickerStyle(.segmented)
                #endif
            }

            Section("Playlist Name") {
                TextField("Optional", text: $customName)
                    .autocorrectionDisabled()
            }

            sourceInput

            Section {
                Button {
                    Task { await addSource() }
                } label: {
                    HStack {
                        Label("Add Playlist", systemImage: "plus")
                        if isAdding {
                            Spacer(); ProgressView()
                        }
                    }
                }
                .disabled(!isInputValid || isAdding)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            if !store.loadedPlaylists.isEmpty {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("Delete All Data", systemImage: "trash")
                    }
                }
            }

            Section("About") {
                NavigationLink {
                    PrivacyPolicyView()
                } label: {
                    Label("Privacy", systemImage: "hand.raised")
                }
            }
        }
        .confirmationDialog("Delete all HTV data?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete All Data", role: .destructive) {
                Task {
                    await store.clearAll()
                    ImageCache.default.clearMemoryCache()
                    await ImageCache.default.clearDiskCache()
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes playlists, credentials, favorites, viewing history, and cached artwork from this device.")
        }
    }

    @ViewBuilder
    private var sourceInput: some View {
        switch sourceTab {
        case .remote:
            Section("M3U Playlist URL") {
                TextField("https://example.com/playlist.m3u", text: $m3uInput)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                    .autocorrectionDisabled()
            }
        case .xtream:
            Section("Xtream Codes Login") {
                TextField("Server URL (e.g. http://provider.com:8080)", text: $xtreamServer)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                    .autocorrectionDisabled()
                TextField("Username", text: $xtreamUsername)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                SecureField("Password", text: $xtreamPassword)
            }
        case .demo, .pasted:
            Section {
                Text("Adds a built-in set of sample HLS streams.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private var isInputValid: Bool {
        switch sourceTab {
        case .remote:
            let trimmed = m3uInput.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && URL(string: trimmed)?.scheme != nil
        case .xtream:
            return !xtreamServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .demo, .pasted:
            return true
        }
    }

    private func addSource() async {
        let source: PlaylistSource
        switch sourceTab {
        case .remote:
            let trimmed = m3uInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed), url.scheme != nil else { return }
            source = .remote(url)
        case .xtream:
            let creds = XtreamCredentials(
                server: xtreamServer.trimmingCharacters(in: .whitespacesAndNewlines),
                username: xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                password: xtreamPassword.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            source = .xtream(creds)
        case .demo, .pasted:
            source = PlaylistSource(kind: .demo)
        }

        isAdding = true
        errorMessage = nil

        let success = await store.addPlaylist(from: source, customName: customName)

        isAdding = false

        if success {
            dismiss()
        } else {
            errorMessage = store.lastErrorDescription ?? "Failed to load playlist. Check your credentials and try again."
        }
    }
}
