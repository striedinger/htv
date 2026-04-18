import SwiftUI
import HTVCore

public struct ChannelListView: View {
    @Bindable private var store: PlaylistStore
    private let onPlay: (Channel, [Channel]) -> Void

    private static let pageSize = 500

    @State private var allFiltered: [Channel] = []
    @State private var visibleCount = ChannelListView.pageSize
    @State private var debouncedSearch = ""
    @State private var debounceTask: Task<Void, Never>?

    public init(store: PlaylistStore, onPlay: @escaping (Channel, [Channel]) -> Void) {
        self.store = store
        self.onPlay = onPlay
    }

    private var displayedChannels: ArraySlice<Channel> {
        allFiltered.prefix(visibleCount)
    }

    #if os(tvOS)
    @FocusState private var focusedChannelID: UUID?
    #endif

    public var body: some View {
        ScrollViewReader { proxy in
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

                ForEach(displayedChannels) { channel in
                    Button { onPlay(channel, Array(allFiltered)) } label: {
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
            #if os(iOS)
            .searchable(text: $store.searchText, prompt: "Search channels")
            #endif
            #if os(tvOS)
            .focusSection()
            .contentMargins(.top, 20, for: .scrollContent)
            .onChange(of: focusedChannelID) {
                if let id = focusedChannelID {
                    withAnimation {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
            #endif
        }
        .onChange(of: store.searchText) { _, newValue in
            debounceTask?.cancel()
            if newValue.isEmpty {
                refilter(search: "")
            } else {
                debounceTask = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    refilter(search: newValue)
                }
            }
        }
        .onChange(of: store.selection) { refilter(search: debouncedSearch) }
        .onChange(of: store.selectedPlaylistID) { refilter(search: debouncedSearch) }
        .onAppear { refilter(search: store.searchText) }
    }

    private func refilter(search: String) {
        debouncedSearch = search
        visibleCount = Self.pageSize
        allFiltered = store.selectedPlaylist?.channels(
            in: store.selection ?? .all,
            searchText: search,
            favoriteIDs: store.favoriteIDs
        ) ?? []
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
            }
        }
        .padding(.vertical, tvValue(8, ios: 0))
        .foregroundStyle(isFocused ? .black : .primary)
        .contentShape(Rectangle())
    }

    private func tvValue<T>(_ tv: T, ios: T) -> T {
        #if os(tvOS)
        tv
        #else
        ios
        #endif
    }
}
