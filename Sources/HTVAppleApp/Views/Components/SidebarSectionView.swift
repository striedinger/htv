import SwiftUI
import HTVCore

public struct SidebarSectionView: View {
    @Bindable private var store: PlaylistStore
    @Binding var isShowingAddPlaylist: Bool
    @State private var groupSearchInput = ""
    @State private var groupSearchDebounced = ""
    @State private var groupDebounceTask: Task<Void, Never>?
    @State private var cachedGroups: [ChannelGroup] = []
    #if os(tvOS)
    @FocusState private var focusedItem: SidebarFocusedItem?
    #endif

    public init(store: PlaylistStore, isShowingAddPlaylist: Binding<Bool>) {
        self.store = store
        _isShowingAddPlaylist = isShowingAddPlaylist
    }

    private var favoriteCount: Int {
        store.selectedPlaylist?.channels.filter { store.favoriteIDs.contains($0.id) }.count ?? 0
    }

    public var body: some View {
        List {
            playlistsSection
            if store.selectedPlaylist != nil {
                librarySection
                groupsSection
            }
        }
        #if os(tvOS)
        .focusSection()
        .listStyle(.grouped)
        #else
        .listStyle(.sidebar)
        #endif
        .searchable(text: $groupSearchInput, prompt: "Filter groups")
        .onChange(of: groupSearchInput) { _, newValue in
            groupDebounceTask?.cancel()
            if newValue.isEmpty {
                groupSearchDebounced = ""
                recomputeGroups()
            } else {
                groupDebounceTask = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    groupSearchDebounced = newValue
                    recomputeGroups()
                }
            }
        }
        .onChange(of: store.selectedPlaylistID) {
            recomputeGroups()
        }
        .onChange(of: store.loadedPlaylists.count) {
            recomputeGroups()
        }
        .task {
            recomputeGroups()
        }
    }

    private func recomputeGroups() {
        let groups = store.groups
        let query = groupSearchDebounced.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            cachedGroups = groups
        } else {
            cachedGroups = groups.filter { $0.title.localizedCaseInsensitiveContains(query) }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var playlistsSection: some View {
        Section {
            ForEach(store.loadedPlaylists) { playlist in
                Button {
                    store.selectPlaylist(playlist.id)
                } label: {
                    #if os(tvOS)
                    let isFocused = focusedItem == .playlist(playlist.id)
                    #else
                    let isFocused = false
                    #endif

                    HStack {
                        Label(playlist.title, systemImage: playlist.source.kind == .xtream ? "server.rack" : "list.bullet")

                        Spacer()

                        Text("\(playlist.channels.count)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(isFocused ? .black : .secondary)
                            .monospacedDigit()

                        if store.selectedPlaylistID == playlist.id {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isFocused ? .black : Color.accentColor)
                        }
                    }
                    .foregroundStyle(primaryRowColor(isFocused: isFocused))
                    .contentShape(Rectangle())
                }
                #if os(tvOS)
                .focused($focusedItem, equals: .playlist(playlist.id))
                #else
                .focusable()
                #endif
                .contextMenu {
                    Button {
                        Task { await store.removePlaylist(id: playlist.id) }
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
            .onDelete { offsets in
                let ids = offsets.map { store.loadedPlaylists[$0].id }
                Task {
                    for id in ids { await store.removePlaylist(id: id) }
                }
            }

            Button {
                isShowingAddPlaylist = true
            } label: {
                Label("Add Playlist", systemImage: "plus")
                    #if os(tvOS)
                    .foregroundStyle(primaryRowColor(isFocused: focusedItem == .addPlaylist))
                    #endif
            }
            #if os(tvOS)
            .focused($focusedItem, equals: .addPlaylist)
            #else
            .focusable()
            #endif
            #if os(iOS)
            .keyboardShortcut("n", modifiers: .command)
            #endif
        } header: {
            Text("Playlists")
        }
    }

    @ViewBuilder
    private var librarySection: some View {
        Section("Library") {
            selectionRow(
                title: "All Channels",
                systemImage: "square.grid.2x2",
                badge: store.selectedPlaylist?.channels.count,
                selection: .all
            )

            selectionRow(
                title: "Favorites",
                systemImage: "heart.fill",
                badge: favoriteCount > 0 ? favoriteCount : nil,
                selection: .favorites
            )
        }
    }

    @ViewBuilder
    private var groupsSection: some View {
        if !cachedGroups.isEmpty {
            Section("Groups (\(cachedGroups.count))") {
                ForEach(cachedGroups) { group in
                    selectionRow(
                        title: group.title,
                        systemImage: "folder",
                        badge: group.channels.count,
                        selection: .group(group.title)
                    )
                }
            }
        }
    }

    // MARK: - Row

    private func selectionRow(title: String, systemImage: String, badge: Int?, selection: PlaylistSelection) -> some View {
        Button {
            store.selection = selection
        } label: {
            #if os(tvOS)
            let isFocused = focusedItem == .selection(selection)
            #else
            let isFocused = false
            #endif

            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                if let badge {
                    Text("\(badge)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isFocused ? .black : .secondary)
                        .monospacedDigit()
                }
            }
            .foregroundStyle(primaryRowColor(isFocused: isFocused))
            .contentShape(Rectangle())
        }
        #if os(tvOS)
        .focused($focusedItem, equals: .selection(selection))
        #else
        .focusable()
        #endif
    }

    private func primaryRowColor(isFocused: Bool) -> Color {
        #if os(tvOS)
        isFocused ? .black : .primary
        #else
        .primary
        #endif
    }
}

#if os(tvOS)
private enum SidebarFocusedItem: Hashable {
    case playlist(UUID)
    case selection(PlaylistSelection)
    case addPlaylist
}
#endif
