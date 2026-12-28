import HTVCore
import SwiftUI

public struct ChannelListView: View {
    @Bindable private var store: PlaylistStore
    private let selection: PlaylistSelection
    private let onPlay: (Channel, [Channel]) -> Void

    private static let pageSize = 500

    @State private var allFiltered: [Channel] = []
    @State private var visibleCount = ChannelListView.pageSize
    @State private var debouncedSearch = ""
    @State private var debounceTask: Task<Void, Never>?
    @State private var filterTask: Task<Void, Never>?
    @State private var isFiltering = false
    #if os(iOS)
        @State private var isSearchPresented = false
    #endif
    #if os(tvOS)
        @FocusState private var focusedChannelID: UUID?
    #endif

    public init(store: PlaylistStore, selection: PlaylistSelection, onPlay: @escaping (Channel, [Channel]) -> Void) {
        self.store = store
        self.selection = selection
        self.onPlay = onPlay
    }

    private var displayedChannels: ArraySlice<Channel> {
        allFiltered.prefix(visibleCount)
    }

    public var body: some View {
        List {
            #if os(tvOS)
                HStack(spacing: 16) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(appLocalized("Search channels"), text: $store.searchText)
                    if !store.searchText.isEmpty {
                        Button {
                            store.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            #endif

            if isFiltering, allFiltered.isEmpty {
                ProgressView()
            }

            ForEach(displayedChannels) { channel in
                channelRowItem(channel)
            }

            if visibleCount < allFiltered.count {
                Color.clear
                    .frame(height: 1)
                    .onAppear {
                        visibleCount += Self.pageSize
                    }
            }
        }
        .listStyle(.plain)
        .htvAmbientListBackground()
        .scrollIndicators(.visible)
        .overlay {
            if !isFiltering, allFiltered.isEmpty {
                emptyState
            }
        }
        #if os(iOS)
        .searchable(text: $store.searchText, isPresented: $isSearchPresented, prompt: appLocalized("Search channels"))
        .background {
            Button(appLocalized("Search")) {
                isSearchPresented = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
        }
        #endif
        #if os(tvOS)
        .focusSection()
        .contentMargins(.top, 20, for: .scrollContent)
        #endif
        .onChange(of: store.searchText) { _, newValue in
            debounceTask?.cancel()
            if newValue.isEmpty {
                scheduleRefilter(search: "")
            } else {
                debounceTask = Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    scheduleRefilter(search: newValue)
                }
            }
        }
        .onChange(of: store.selectedPlaylistID) { scheduleRefilter(search: debouncedSearch) }
        .onChange(of: store.selectedPlaylist?.loadedAt) { scheduleRefilter(search: debouncedSearch) }
        .onChange(of: store.favoriteIDs) { scheduleRefilter(search: debouncedSearch) }
        .onChange(of: store.favoriteGroupTitles) { scheduleRefilter(search: debouncedSearch) }
        .onAppear {
            scheduleRefilter(search: store.searchText)
        }
        .onDisappear {
            debounceTask?.cancel()
            filterTask?.cancel()
        }
    }

    @ViewBuilder
    private func channelRowItem(_ channel: Channel) -> some View {
        let isFav = store.favoriteIDs.contains(channel.id)
        #if os(tvOS)
            tvChannelRow(channel, isFavorite: isFav)
        #else
            iosChannelRow(channel, isFavorite: isFav)
        #endif
    }

    #if os(tvOS)
        private func tvChannelRow(_ channel: Channel, isFavorite: Bool) -> some View {
            Button { onPlay(channel, allFiltered) } label: {
                ChannelRow(channel: channel, isFavorite: isFavorite, isFocused: isFocused(channel))
            }
            .id(channel.id)
            .focused($focusedChannelID, equals: channel.id)
            .contextMenu {
                Button {
                    let id = channel.id
                    Task {
                        await store.toggleFavorite(channel)
                        focusedChannelID = id
                    }
                } label: {
                    Label(
                        isFavorite ? appLocalized("Remove from Favorites") : appLocalized("Add to Favorites"),
                        systemImage: isFavorite ? "heart.slash" : "heart"
                    )
                }
            }
        }
    #else
        private func iosChannelRow(_ channel: Channel, isFavorite: Bool) -> some View {
            HStack(spacing: 12) {
                Button { onPlay(channel, allFiltered) } label: {
                    ChannelRow(channel: channel, isFavorite: false, isFocused: false)
                }
                .buttonStyle(.plain)
                .focusable()

                Button {
                    Task { await store.toggleFavorite(channel) }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isFavorite ? .pink : .secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(isFavorite ? appLocalized("Remove from Favorites") : appLocalized("Add to Favorites"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .id(channel.id)
            .swipeActions(edge: .trailing) {
                Button {
                    Task { await store.toggleFavorite(channel) }
                } label: {
                    Label(
                        isFavorite ? appLocalized("Unfavorite") : appLocalized("Favorite"),
                        systemImage: isFavorite ? "heart.slash" : "heart"
                    )
                }
                .tint(isFavorite ? .gray : .red)
            }
        }
    #endif

    private func scheduleRefilter(search: String) {
        debouncedSearch = search
        visibleCount = Self.pageSize
        filterTask?.cancel()

        guard let playlist = store.selectedPlaylist else {
            allFiltered = []
            isFiltering = false
            return
        }

        let favoriteIDs = store.favoriteIDs
        let favoriteGroupTitles = store.favoriteGroupTitles
        isFiltering = true
        filterTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                playlist.channels(
                    in: selection,
                    searchText: search,
                    favoriteIDs: favoriteIDs,
                    favoriteGroupTitles: favoriteGroupTitles
                )
            }
            let channels = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            guard !Task.isCancelled else { return }
            allFiltered = channels
            isFiltering = false
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !debouncedSearch.htvSearchQuery.isEmpty {
            ContentUnavailableView.search(text: debouncedSearch)
        } else {
            switch selection {
            case .favorites:
                ContentUnavailableView(
                    appLocalized("No Favorite Channels"),
                    systemImage: "heart",
                    description: Text(favoriteHint)
                )
            case .favoriteGroups:
                ContentUnavailableView(
                    appLocalized("No Favorite Groups"),
                    systemImage: "star",
                    description: Text(appLocalized("Star a group from the Groups list to see its channels here."))
                )
            case .all, .group:
                ContentUnavailableView(appLocalized("No Channels"), systemImage: "tv")
            }
        }
    }

    private var favoriteHint: String {
        #if os(tvOS)
            appLocalized("Press and hold a channel to add it to your favorites.")
        #else
            appLocalized("Tap the heart next to any channel to save it here.")
        #endif
    }

    private func isFocused(_ channel: Channel) -> Bool {
        #if os(tvOS)
            focusedChannelID == channel.id
        #else
            false
        #endif
    }
}

private struct ChannelRow: View {
    let channel: Channel
    let isFavorite: Bool
    let isFocused: Bool

    private var artworkSize: CGFloat {
        #if os(tvOS)
            76
        #else
            54
        #endif
    }

    var body: some View {
        HStack(spacing: tvValue(22, ios: 14)) {
            ChannelArtworkView(channel: channel, size: artworkSize)

            VStack(alignment: .leading, spacing: tvValue(6, ios: 3)) {
                Text(channel.name)
                    .font(tvValue(.title3, ios: .headline))
                    .foregroundStyle(isFocused ? .black : .primary)
                    .lineLimit(1)

                Text(channel.normalizedGroupTitle)
                    .font(tvValue(.body, ios: .subheadline))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.7) : .secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isFavorite {
                Image(systemName: "heart.fill")
                    .font(tvValue(.body, ios: .subheadline))
                    .foregroundStyle(.red)
                    .accessibilityLabel(appLocalized("Favorite"))
            }
        }
        .padding(.vertical, tvValue(10, ios: 4))
        .foregroundStyle(isFocused ? .black : .primary)
        .contentShape(Rectangle())
    }

    private func tvValue<T>(_ tvOS: T, ios: T) -> T {
        #if os(tvOS)
            tvOS
        #else
            ios
        #endif
    }
}
