import HTVCore
import SwiftUI

public struct GroupPickerView: View {
    @Bindable private var store: PlaylistStore
    private let onSelect: (PlaylistSelection) -> Void
    private static let pageSize = 100

    @State private var allFiltered: [ChannelGroupSummary] = []
    @State private var visibleCount = GroupPickerView.pageSize
    @State private var debounceTask: Task<Void, Never>?
    @State private var filterTask: Task<Void, Never>?
    @State private var isFiltering = false

    private var displayedGroups: ArraySlice<ChannelGroupSummary> {
        allFiltered.prefix(visibleCount)
    }

    public init(store: PlaylistStore, onSelect: @escaping (PlaylistSelection) -> Void) {
        self.store = store
        self.onSelect = onSelect
    }

    public var body: some View {
        List {
            #if os(tvOS)
                HStack(spacing: 16) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search groups", text: $store.groupSearchText)
                    if !store.groupSearchText.isEmpty {
                        Button {
                            store.groupSearchText = ""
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

            ForEach(displayedGroups) { group in
                Button {
                    onSelect(.group(group.title))
                } label: {
                    GroupRow(group: group, isFavorite: store.isFavoriteGroup(title: group.title))
                }
                .id(group.id)
                #if os(tvOS)
                    .contextMenu {
                        Button {
                            Task {
                                await store.toggleFavoriteGroup(title: group.title)
                            }
                        } label: {
                            Label(
                                store.isFavoriteGroup(title: group.title)
                                    ? "Remove Favorite Group"
                                    : "Add Favorite Group",
                                systemImage: store.isFavoriteGroup(title: group.title) ? "star.slash" : "star"
                            )
                        }
                    }
                #else
                    #if os(iOS)
                        .focusable()
                        .swipeActions(edge: .trailing) {
                            Button {
                                Task {
                                    await store.toggleFavoriteGroup(title: group.title)
                                }
                            } label: {
                                Label(
                                    store.isFavoriteGroup(title: group.title)
                                        ? "Unfavorite Group"
                                        : "Favorite Group",
                                    systemImage: store.isFavoriteGroup(title: group.title) ? "star.slash" : "star"
                                )
                            }
                            .tint(store.isFavoriteGroup(title: group.title) ? .gray : .yellow)
                        }
                    #endif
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
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if !isFiltering, allFiltered.isEmpty {
                if store.groupSearchText.htvSearchQuery.isEmpty {
                    ContentUnavailableView("No Groups", systemImage: "folder")
                } else {
                    ContentUnavailableView.search(text: store.groupSearchText)
                }
            }
        }
        #if os(iOS)
        .searchable(text: $store.groupSearchText, prompt: "Search groups")
        #endif
        #if os(tvOS)
        .focusSection()
        .contentMargins(.top, 20, for: .scrollContent)
        #endif
        .onChange(of: store.groupSearchText) { _, newValue in
            debounceTask?.cancel()
            if newValue.isEmpty {
                scheduleFilter(search: "")
            } else {
                debounceTask = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    scheduleFilter(search: newValue)
                }
            }
        }
        .onChange(of: store.selectedPlaylistID) { scheduleFilter(search: store.groupSearchText) }
        .onChange(of: store.selectedPlaylist?.loadedAt) { scheduleFilter(search: store.groupSearchText) }
        .onAppear {
            scheduleFilter(search: store.groupSearchText)
        }
        .onDisappear {
            debounceTask?.cancel()
            filterTask?.cancel()
        }
    }

    private func scheduleFilter(search: String) {
        let query = search.htvSearchQuery
        visibleCount = Self.pageSize
        filterTask?.cancel()

        let groups = store.groupSummaries
        isFiltering = true
        filterTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                guard !query.isEmpty else { return groups }
                return groups.filter { !Task.isCancelled && $0.title.localizedCaseInsensitiveContains(query) }
            }
            let filtered = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            guard !Task.isCancelled else { return }
            allFiltered = filtered
            isFiltering = false
        }
    }
}

private struct GroupRow: View {
    let group: ChannelGroupSummary
    let isFavorite: Bool

    var body: some View {
        HStack {
            Label(group.title, systemImage: "folder")
            Spacer()
            Text("\(group.count)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)
            }
        }
        .contentShape(Rectangle())
    }
}
