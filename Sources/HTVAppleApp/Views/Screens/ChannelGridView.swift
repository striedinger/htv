import SwiftUI
import HTVCore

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

                if isFiltering && allFiltered.isEmpty {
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
            #if os(iOS)
            .searchable(text: $store.searchText, prompt: "Search channels")
            #if DEBUG
            .background(SearchActivityLogger(name: "Channel"))
            #endif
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
            PerformanceLog.event("Channel search changed count=\(newValue.count)")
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
            PerformanceLog.event("Channel list appeared")
            scheduleRefilter(search: store.searchText)
        }
        .onDisappear {
            debounceTask?.cancel()
            filterTask?.cancel()
        }
    }

    private func scheduleRefilter(search: String) {
        let query = search.htvSearchQuery
        logSearchDiagnostics(raw: search, query: query)
        PerformanceLog.event("Channel filter scheduled empty=\(query.isEmpty)")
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
            PerformanceLog.event("Channel filter finished count=\(channels.count)")
            if !query.isEmpty, channels.isEmpty {
                Self.logNoChannelMatches(
                    query: query,
                    baseCount: playlist.channels(
                        in: selection,
                        favoriteIDs: favoriteIDs,
                        favoriteGroupTitles: favoriteGroupTitles
                    ).count
                )
            }
        }
    }

    private func logSearchDiagnostics(raw: String, query: String) {
        #if DEBUG
        PerformanceLog.event(
            """
            Channel search diagnostic rawCount=\(raw.count) queryCount=\(query.count) \
            hidden=\(Self.hasHiddenInputScalars(raw)) rawScalars=\(Self.scalarHex(raw)) query=\(Self.debugSearchText(query))
            """
        )
        #endif
    }

    private static func logNoChannelMatches(query: String, baseCount: Int) {
        #if DEBUG
        PerformanceLog.event(
            """
            Channel search zero matches query=\(debugSearchText(query)) \
            queryScalars=\(scalarHex(query)) searchedChannels=\(baseCount)
            """
        )
        #endif
    }

    private static func scalarHex(_ text: String) -> String {
        text.unicodeScalars.prefix(48).map { scalar in
            String(format: "U+%04X", scalar.value)
        }.joined(separator: ",")
    }

    private static func debugSearchText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    private static func hasHiddenInputScalars(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.value == 0xFFFC || scalar.value == 0x200B || scalar.value == 0x200C || scalar.value == 0x200D || scalar.value == 0xFEFF
        }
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
