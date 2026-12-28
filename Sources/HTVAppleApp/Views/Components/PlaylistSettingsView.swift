import HTVCore
import Kingfisher
import SwiftUI

public struct PlaylistSettingsView: View {
    @Bindable private var store: PlaylistStore
    private let editingPlaylist: Playlist?
    @Environment(\.dismiss) private var dismiss

    @State private var sourceTab: PlaylistSourceKind
    @State private var customName: String
    @State private var m3uInput: String
    @State private var pastedInput: String
    @State private var xtreamServer: String
    @State private var xtreamUsername: String
    @State private var xtreamPassword: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false

    public init(store: PlaylistStore, editingPlaylist: Playlist? = nil) {
        self.store = store
        self.editingPlaylist = editingPlaylist

        let existingSource = editingPlaylist.flatMap { store.source(for: $0.id) } ?? editingPlaylist?.source
        _sourceTab = State(initialValue: existingSource?.kind ?? .remote)
        _customName = State(initialValue: editingPlaylist?.title ?? "")
        _m3uInput = State(initialValue: existingSource?.kind == .remote ? (existingSource?.value ?? "") : "")
        _pastedInput = State(initialValue: existingSource?.kind == .pasted ? (existingSource?.value ?? "") : "")
        _xtreamServer = State(initialValue: existingSource?.xtreamCredentials?.server ?? "")
        _xtreamUsername = State(initialValue: existingSource?.xtreamCredentials?.username ?? "")
        _xtreamPassword = State(initialValue: existingSource?.xtreamCredentials?.password ?? "")
    }

    private var isEditing: Bool {
        editingPlaylist != nil
    }

    private var navigationTitleText: String {
        isEditing ? appLocalized("Edit Playlist") : appLocalized("Add Playlist")
    }

    public var body: some View {
        #if os(tvOS)
            settingsForm
                .navigationTitle(navigationTitleText)
                .preferredColorScheme(.dark)
        #else
            NavigationStack {
                settingsForm
                    .navigationTitle(navigationTitleText)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .cancel) { dismiss() }
                        }
                    }
            }
            .interactiveDismissDisabled(isSaving)
            .preferredColorScheme(.dark)
        #endif
    }

    private var settingsForm: some View {
        Form {
            if !isEditing {
                Section {
                    Picker(selection: $sourceTab) {
                        Label(appLocalized("Link"), systemImage: "link").tag(PlaylistSourceKind.remote)
                        Label(appLocalized("Account"), systemImage: "server.rack").tag(PlaylistSourceKind.xtream)
                        Label(appLocalized("Paste"), systemImage: "doc.on.clipboard").tag(PlaylistSourceKind.pasted)
                        Label(appLocalized("Demo"), systemImage: "play.rectangle").tag(PlaylistSourceKind.demo)
                    } label: {
                        Label(appLocalized("How would you like to add channels?"), systemImage: "list.bullet.rectangle")
                    }
                    #if os(tvOS)
                    .pickerStyle(.inline)
                    #else
                    .pickerStyle(.segmented)
                    #endif
                } header: {
                    Text(appLocalized("Playlist Type"))
                }
            }

            Section {
                TextField(appLocalized("e.g. Living Room TV"), text: $customName)
                    .autocorrectionDisabled()
            } header: {
                Text(appLocalized("Name"))
            } footer: {
                Text(appLocalized("Give this playlist an easy-to-recognize name."))
            }

            sourceInput

            Section {
                Button {
                    Task { await saveSource() }
                } label: {
                    HStack {
                        Spacer()
                        Label(
                            isEditing ? appLocalized("Save Changes") : appLocalized("Add Playlist"),
                            systemImage: isEditing ? "checkmark" : "plus"
                        )
                        .font(.headline)
                        if isSaving {
                            ProgressView()
                                .padding(.leading, 8)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                .disabled(!isInputValid || isSaving)
                .listRowBackground(Color.clear)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            if !isEditing, !store.loadedPlaylists.isEmpty {
                Section {
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label(appLocalized("Delete All Data"), systemImage: "trash")
                    }
                }
            }

            if !isEditing {
                Section(appLocalized("About")) {
                    NavigationLink {
                        PrivacyPolicyView()
                    } label: {
                        Label(appLocalized("Privacy"), systemImage: "hand.raised")
                    }
                }
            }
        }
        .htvAmbientListBackground()
        .confirmationDialog(appLocalized("Delete all HTV data?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button(appLocalized("Delete All Data"), role: .destructive) {
                Task {
                    await store.clearAll()
                    ImageCache.default.clearMemoryCache()
                    await ImageCache.default.clearDiskCache()
                    dismiss()
                }
            }
            Button(appLocalized("Cancel"), role: .cancel) {}
        } message: {
            Text(appLocalized("This removes playlists, credentials, favorites, viewing history, and cached artwork from this device."))
        }
    }

    @ViewBuilder
    private var sourceInput: some View {
        switch sourceTab {
        case .remote:
            Section {
                TextField("https://example.com/playlist.m3u", text: $m3uInput)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                    .autocorrectionDisabled()
            } header: {
                Text(appLocalized("Playlist Link (M3U)"))
            } footer: {
                Text(appLocalized("Paste the web address provided by your TV service."))
            }
        case .xtream:
            Section {
                TextField(appLocalized("Server address (e.g. http://provider.com:8080)"), text: $xtreamServer)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                #endif
                    .autocorrectionDisabled()
                TextField(appLocalized("Username"), text: $xtreamUsername)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
                    .autocorrectionDisabled()
                SecureField(appLocalized("Password"), text: $xtreamPassword)
            } header: {
                Text(appLocalized("Xtream Codes Login"))
            } footer: {
                Text(appLocalized("Your login is encrypted and stored only on this device."))
            }
        case .pasted:
            Section {
                #if os(iOS)
                    TextEditor(text: $pastedInput)
                        .frame(minHeight: 140)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                #else
                    TextField(appLocalized("Paste #EXTM3U playlist text"), text: $pastedInput, axis: .vertical)
                        .autocorrectionDisabled()
                #endif
            } header: {
                Text(appLocalized("Playlist Text (M3U)"))
            } footer: {
                Text(appLocalized("Paste the full text of an M3U playlist starting with #EXTM3U."))
            }
        case .demo:
            Section {
                Text(appLocalized("Adds a built-in set of free sample channels so you can test playback right away."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var isInputValid: Bool {
        switch sourceTab {
        case .remote:
            let trimmed = m3uInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else { return false }
            return scheme == "http" || scheme == "https"
        case .xtream:
            return !xtreamServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !xtreamPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .pasted:
            return !pastedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .demo:
            return true
        }
    }

    private func buildSource() -> PlaylistSource? {
        switch sourceTab {
        case .remote:
            let trimmed = m3uInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed), url.scheme != nil else { return nil }
            return .remote(url)
        case .xtream:
            let creds = XtreamCredentials(
                server: xtreamServer.trimmingCharacters(in: .whitespacesAndNewlines),
                username: xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                password: xtreamPassword.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            return .xtream(creds)
        case .pasted:
            return .pasted(pastedInput.trimmingCharacters(in: .whitespacesAndNewlines))
        case .demo:
            return PlaylistSource(kind: .demo)
        }
    }

    private func saveSource() async {
        guard let source = buildSource() else { return }

        isSaving = true
        errorMessage = nil

        let success: Bool
        if let editingPlaylist {
            if sourceTab == .demo {
                let targetTitle = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                success = targetTitle.isEmpty ? true : await store.renamePlaylist(id: editingPlaylist.id, title: targetTitle)
            } else {
                success = await store.updatePlaylistSource(id: editingPlaylist.id, source: source, customName: customName)
            }
        } else {
            success = await store.addPlaylist(from: source, customName: customName)
        }

        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.lastErrorDescription ?? appLocalized("Could not load this playlist. Please check the details and try again.")
        }
    }
}
