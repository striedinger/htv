import SwiftUI
import HTVCore

public struct HTVRootView: View {
    @State private var store: PlaylistStore
    @State private var playerViewModel: PlayerViewModel
    @State private var isShowingSettings = false
    @State private var navigationPath: [HTVNavigationRoute] = []

    public init(
        store: PlaylistStore = PlaylistStore(
            cacheStore: EncryptedJSONPlaylistCacheStore(fileURL: PlaylistCacheFile.defaultURL()),
            preferencesStore: EncryptedJSONPlaylistPreferencesStore(fileURL: PlaylistPreferencesFile.defaultURL())
        ),
        playerViewModel: PlayerViewModel = PlayerViewModel()
    ) {
        playerViewModel.onChannelPlayed = { channel in
            Task {
                await store.recordLastPlayed(channel)
            }
        }
        _store = State(initialValue: store)
        _playerViewModel = State(initialValue: playerViewModel)
    }

    public var body: some View {
        NavigationStack(path: $navigationPath) {
            SidebarSectionView(
                store: store,
                isShowingAddPlaylist: $isShowingSettings,
                onSelectChannels: openChannels,
                onResumeChannel: play,
                onShowGroups: { navigationPath.append(.groups) }
            )
                .navigationTitle("HTV")
                .toolbar {
                    if store.isLoading {
                        ToolbarItem(placement: .automatic) {
                            ProgressView()
                        }
                    }
                }
                .navigationDestination(for: HTVNavigationRoute.self) { route in
                    destination(for: route)
                }
                #if os(tvOS)
                .navigationDestination(isPresented: $isShowingSettings) {
                    PlaylistSettingsView(store: store)
                }
                #endif
        }
        .task {
            await store.bootstrap()
        }
        .onChange(of: navigationPath) { _, newValue in
            PerformanceLog.event("Navigation path \(newValue)")
        }
        #if !os(tvOS)
        .sheet(isPresented: $isShowingSettings) {
            PlaylistSettingsView(store: store)
        }
        #endif
        #if os(tvOS)
        .fullScreenCover(isPresented: Binding(
            get: { playerViewModel.isPresentingPlayer },
            set: { if !$0 { playerViewModel.stop() } }
        )) {
            TVPlayerPresenter(playerViewModel: playerViewModel)
                .ignoresSafeArea()
        }
        #else
        .background {
            #if os(iOS)
            NativePlayerPresenter(playerViewModel: playerViewModel)
            #if DEBUG
            KeyboardDiagnosticsView()
            #endif
            #endif
        }
        #endif
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func destination(for route: HTVNavigationRoute) -> some View {
        switch route {
        case let .channels(selection):
            ChannelListView(store: store, selection: selection) { channel, filteredList in
                play(channel, in: filteredList)
            }
            .navigationTitle(store.selectedPlaylist?.title ?? "Channels")
            .toolbar { refreshToolbarItem }
        case .groups:
            GroupPickerView(store: store) { selection in
                openChannels(selection)
            }
            .navigationTitle("Groups")
            .toolbar { refreshToolbarItem }
        }
    }

    @ToolbarContentBuilder
    private var refreshToolbarItem: some ToolbarContent {
        ToolbarItem(placement: refreshToolbarPlacement) {
            Button {
                Task { await store.refreshSelected() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("Refresh Playlist")
            .help("Refresh Playlist")
            .disabled(store.isLoading)
            #if os(iOS)
            .keyboardShortcut("r", modifiers: .command)
            #endif
        }
    }

    private var refreshToolbarPlacement: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .automatic
        #endif
    }

    private func openChannels(_ selection: PlaylistSelection) {
        PerformanceLog.event("Open channels selection=\(selection)")
        navigationPath.append(.channels(selection))
    }

    private func play(_ channel: Channel, in list: [Channel]) {
        playerViewModel.play(channel, in: list)
    }
}

private enum HTVNavigationRoute: Hashable, CustomStringConvertible {
    case groups
    case channels(PlaylistSelection)

    var description: String {
        switch self {
        case .groups:
            "groups"
        case let .channels(selection):
            "channels(\(selection))"
        }
    }
}
