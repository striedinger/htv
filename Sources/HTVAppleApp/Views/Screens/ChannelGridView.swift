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

    public init(store: PlaylistStore, selection: PlaylistSelection, onPlay: @escaping (Channel, [Channel]) -> Void) {
        self.store = store
        self.selection = selection
        self.onPlay = onPlay
    }

    private var displayedChannels: ArraySlice<Channel> {
        allFiltered.prefix(visibleCount)
    }

    #if os(tvOS)
        @FocusState private var focusedChannelID: UUID?
    #endif

    public var body: some View {
        List {
            #if os(tvOS)
                HStack(spacing: 16) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search channels", text: $store.searchText)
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
                Button { onPlay(channel, allFiltered) } label: {
                    ChannelRow(
                        channel: channel,
                        isFavorite: store.favoriteIDs.contains(channel.id),
                        isFocused: isFocused(channel)
                    )
                }
                .id(channel.id)
                #if os(tvOS)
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
                                store.favoriteIDs.contains(channel.id) ? "Remove Favorite" : "Add Favorite",
                                systemImage: store.favoriteIDs.contains(channel.id) ? "heart.slash" : "heart"
                            )
                        }
                    }
                #else
                    .focusable()
                    .swipeActions(edge: .trailing) {
                        Button {
                            Task { await store.toggleFavorite(channel) }
                        } label: {
                            Label(
                                store.favoriteIDs.contains(channel.id) ? "Unfavorite" : "Favorite",
                                systemImage: store.favoriteIDs.contains(channel.id) ? "heart.slash" : "heart"
                            )
                        }
                        .tint(store.favoriteIDs.contains(channel.id) ? .gray : .red)
                    }
                #endif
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
        .scrollIndicators(.visible)
        .overlay {
            if !isFiltering, allFiltered.isEmpty {
                emptyState
            }
        }
        #if os(iOS)
        .searchable(text: $store.searchText, prompt: "Search channels")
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
                    try? await Task.sleep(for: .milliseconds(400))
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
                    "No Favorite Channels",
                    systemImage: "heart",
                    description: Text(favoriteHint)
                )
            case .favoriteGroups:
                ContentUnavailableView(
                    "No Favorite Groups",
                    systemImage: "star",
                    description: Text("Favorite a group from the Groups list to see its channels here.")
                )
            case .all, .group:
                ContentUnavailableView("No Channels", systemImage: "tv")
            }
        }
    }

    private var favoriteHint: String {
        #if os(tvOS)
            "Press and hold a channel to add it to your favorites."
        #else
            "Swipe left on a channel to add it to your favorites."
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
            64
        #else
            40
        #endif
    }

    var body: some View {
        HStack(spacing: tvValue(20, ios: 12)) {
            ChannelArtworkView(channel: channel, size: artworkSize)

            VStack(alignment: .leading, spacing: tvValue(6, ios: 2)) {
                Text(channel.name)
                    .font(tvValue(.title3, ios: .body))
                    .foregroundStyle(isFocused ? .black : .primary)
                    .lineLimit(1)

                Text(channel.normalizedGroupTitle)
                    .font(tvValue(.body, ios: .caption))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.7) : .secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isFavorite {
                Image(systemName: "heart.fill")
                    .font(tvValue(.body, ios: .caption))
                    .foregroundStyle(.red)
                    .accessibilityLabel("Favorite")
            }
        }
        .padding(.vertical, tvValue(8, ios: 0))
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
