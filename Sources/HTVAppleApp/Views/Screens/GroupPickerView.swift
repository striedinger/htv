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
                    TextField(appLocalized("Search groups"), text: $store.groupSearchText)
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
                groupRowItem(group)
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
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if !isFiltering, allFiltered.isEmpty {
                if store.groupSearchText.htvSearchQuery.isEmpty {
                    ContentUnavailableView(appLocalized("No Groups"), systemImage: "folder")
                } else {
                    ContentUnavailableView.search(text: store.groupSearchText)
                }
            }
        }
        #if os(iOS)
        .searchable(text: $store.groupSearchText, prompt: appLocalized("Search groups"))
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

    @ViewBuilder
    private func groupRowItem(_ group: ChannelGroupSummary) -> some View {
        let isFav = store.isFavoriteGroup(title: group.title)
        #if os(tvOS)
            tvGroupRow(group, isFavorite: isFav)
        #else
            iosGroupRow(group, isFavorite: isFav)
        #endif
    }

    #if os(tvOS)
        private func tvGroupRow(_ group: ChannelGroupSummary, isFavorite: Bool) -> some View {
            Button {
                onSelect(.group(group.title))
            } label: {
                GroupRow(group: group, isFavorite: isFavorite)
            }
            .id(group.id)
            .contextMenu {
                Button {
                    Task { await store.toggleFavoriteGroup(title: group.title) }
                } label: {
                    Label(
                        isFavorite ? appLocalized("Remove Favorite Group") : appLocalized("Add Favorite Group"),
                        systemImage: isFavorite ? "star.slash" : "star"
                    )
                }
            }
        }
    #else
        private func iosGroupRow(_ group: ChannelGroupSummary, isFavorite: Bool) -> some View {
            HStack(spacing: 12) {
                Button {
                    onSelect(.group(group.title))
                } label: {
                    GroupRow(group: group, isFavorite: false)
                }
                .buttonStyle(.plain)
                #if os(iOS)
                    .focusable()
                #endif

                Button {
                    Task { await store.toggleFavoriteGroup(title: group.title) }
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isFavorite ? .yellow : .secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(isFavorite ? appLocalized("Remove Favorite Group") : appLocalized("Add Favorite Group"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .id(group.id)
            #if os(iOS)
                .swipeActions(edge: .trailing) {
                    Button {
                        Task { await store.toggleFavoriteGroup(title: group.title) }
                    } label: {
                        Label(
                            isFavorite ? appLocalized("Unfavorite Group") : appLocalized("Favorite Group"),
                            systemImage: isFavorite ? "star.slash" : "star"
                        )
                    }
                    .tint(isFavorite ? .gray : .yellow)
                }
            #endif
        }
    #endif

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
        HStack(spacing: 14) {
            Image(systemName: "folder.fill")
                .font(.title3)
                .foregroundStyle(.cyan)
                .frame(width: 38, height: 38)
                .background(Color.cyan.opacity(0.16), in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(group.count == 1 ? appLocalized("1 channel") : appLocalized("\(group.count) channels"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()

            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.subheadline)
                    .foregroundStyle(.yellow)
            }
        }
        .contentShape(Rectangle())
    }
}
