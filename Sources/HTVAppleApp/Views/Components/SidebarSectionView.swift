import HTVCore
import SwiftUI
#if os(iOS)
    import UIKit
#endif

public struct SidebarSectionView: View {
    @Bindable private var store: PlaylistStore
    @Binding var isShowingAddPlaylist: Bool
    private let onSelectChannels: (PlaylistSelection) -> Void
    private let onResumeChannel: (Channel, [Channel]) -> Void
    private let onShowGroups: () -> Void
    private static let groupPageSize = 60

    @State private var favoriteCountTask: Task<Void, Never>?
    @State private var cachedFavoriteCount = 0
    #if os(tvOS)
        @FocusState private var focusedItem: SidebarFocusedItem?
    #endif

    public init(
        store: PlaylistStore,
        isShowingAddPlaylist: Binding<Bool>,
        onSelectChannels: @escaping (PlaylistSelection) -> Void,
        onResumeChannel: @escaping (Channel, [Channel]) -> Void,
        onShowGroups: @escaping () -> Void
    ) {
        self.store = store
        self.onSelectChannels = onSelectChannels
        self.onResumeChannel = onResumeChannel
        self.onShowGroups = onShowGroups
        _isShowingAddPlaylist = isShowingAddPlaylist
    }

    private var favoriteGroupCount: Int {
        store.groupSummaries.reduce(into: 0) { count, group in
            if store.favoriteGroupTitles.contains(group.title) {
                count += 1
            }
        }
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
        .onChange(of: store.selectedPlaylistID) {
            scheduleFavoriteCountRecompute()
        }
        .onChange(of: store.loadedPlaylists.count) {
            scheduleFavoriteCountRecompute()
        }
        .onChange(of: store.selectedPlaylist?.loadedAt) {
            scheduleFavoriteCountRecompute()
        }
        .onChange(of: store.favoriteIDs) {
            scheduleFavoriteCountRecompute()
        }
        .task {
            scheduleFavoriteCountRecompute()
        }
        .onDisappear {
            favoriteCountTask?.cancel()
        }
    }

    private func scheduleFavoriteCountRecompute() {
        guard let playlist = store.selectedPlaylist else {
            cachedFavoriteCount = 0
            return
        }

        let channels = playlist.channels
        let favoriteIDs = store.favoriteIDs
        favoriteCountTask?.cancel()
        favoriteCountTask = Task {
            let worker = Task.detached(priority: .utility) {
                channels.reduce(into: 0) { count, channel in
                    if !Task.isCancelled, favoriteIDs.contains(channel.id) {
                        count += 1
                    }
                }
            }
            let count = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            guard !Task.isCancelled else { return }
            cachedFavoriteCount = count
        }
    }

    // MARK: - Sections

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
                    for id in ids {
                        await store.removePlaylist(id: id)
                    }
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

    private var librarySection: some View {
        Section("Library") {
            if let channel = store.resumableChannel,
               let playlist = store.selectedPlaylist
            {
                Button {
                    dismissKeyboard()
                    onResumeChannel(channel, playlist.channels)
                } label: {
                    Label("Resume playing \(channel.name)", systemImage: "play.circle.fill")
                }
                .contextMenu {
                    Button {
                        Task {
                            await store.clearLastPlayed()
                        }
                    } label: {
                        Label("Clear Resume", systemImage: "xmark.circle")
                    }
                }
                #if os(iOS)
                .focusable()
                #endif
            }

            selectionRow(
                title: "All Channels",
                systemImage: "square.grid.2x2",
                badge: store.selectedPlaylist?.channels.count,
                selection: .all
            )

            selectionRow(
                title: "Channel Favorites",
                systemImage: "heart.fill",
                badge: cachedFavoriteCount > 0 ? cachedFavoriteCount : nil,
                selection: .favorites
            )
        }
    }

    private var groupsSection: some View {
        Section("Groups") {
            Button {
                dismissKeyboard()
                onShowGroups()
            } label: {
                HStack {
                    Label("Groups", systemImage: "folder")
                    Spacer()
                    Text("\(store.groupSummaries.count)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }

            selectionRow(
                title: "Group Favorites",
                systemImage: "heart.fill",
                badge: favoriteGroupCount > 0 ? favoriteGroupCount : nil,
                selection: .favoriteGroups
            )
        }
    }

    // MARK: - Row

    private func selectionRow(title: String, systemImage: String, badge: Int?, selection: PlaylistSelection) -> some View {
        Button {
            dismissKeyboard()
            onSelectChannels(selection)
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

    private func dismissKeyboard() {
        #if os(iOS)
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
