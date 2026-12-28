import HTVCore
import SwiftUI

public struct HTVRootView: View {
    @State private var store: PlaylistStore
    @State private var playerViewModel: PlayerViewModel
    @State private var isShowingSettings = false
    @State private var editingPlaylist: Playlist?
    @State private var navigationPath: [HTVNavigationRoute] = []
    @State private var splitRoute: HTVNavigationRoute = .channels(.all)
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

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
        rootNavigation
            .safeAreaInset(edge: .top, spacing: 0) {
                if let warning = store.warningMessage {
                    warningBanner(warning)
                }
            }
            .task {
                await store.bootstrap()
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active else { return }
                Task { await store.refreshStaleSources() }
            }
        #if !os(tvOS)
            .sheet(isPresented: $isShowingSettings) {
                PlaylistSettingsView(store: store)
            }
            .sheet(item: $editingPlaylist) { playlist in
                PlaylistSettingsView(store: store, editingPlaylist: playlist)
            }
        #endif
        #if os(tvOS)
            .fullScreenCover(isPresented: Binding(
                get: { playerViewModel.isPresentingPlayer },
                set: {
                    if !$0 {
                        playerViewModel.stop()
                    }
                }
            )) {
                TVPlayerPresenter(playerViewModel: playerViewModel)
                    .ignoresSafeArea()
            }
        #else
            .background {
                #if os(iOS)
                    NativePlayerPresenter(playerViewModel: playerViewModel)
                #endif
            }
        #endif
            .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var rootNavigation: some View {
        #if os(iOS)
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    sidebarView
                        .navigationTitle("HTV")
                        .toolbar { loadingToolbarItem }
                } detail: {
                    NavigationStack(path: $navigationPath) {
                        destination(for: splitRoute)
                            .navigationDestination(for: HTVNavigationRoute.self) { route in
                                destination(for: route)
                            }
                    }
                }
            } else {
                compactNavigationStack
            }
        #else
            compactNavigationStack
        #endif
    }

    private var compactNavigationStack: some View {
        NavigationStack(path: $navigationPath) {
            sidebarView
                .navigationTitle("HTV")
                .toolbar { loadingToolbarItem }
                .navigationDestination(for: HTVNavigationRoute.self) { route in
                    destination(for: route)
                }
            #if os(tvOS)
                .navigationDestination(isPresented: $isShowingSettings) {
                    PlaylistSettingsView(store: store)
                }
                .navigationDestination(item: $editingPlaylist) { playlist in
                    PlaylistSettingsView(store: store, editingPlaylist: playlist)
                }
            #endif
        }
    }

    private var sidebarView: some View {
        SidebarSectionView(
            store: store,
            isShowingAddPlaylist: $isShowingSettings,
            onEditPlaylist: { playlist in
                editingPlaylist = playlist
            },
            onSelectChannels: openChannels,
            onResumeChannel: play,
            onShowGroups: openGroups
        )
    }

    private func warningBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .font(.title3)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 8)

            Button(appLocalized("Try Again")) {
                Task { await store.refreshSelected() }
            }
            .buttonStyle(.glassProminent)
            .disabled(store.isLoading)

            Button {
                store.dismissWarning()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.glass)
            .accessibilityLabel(appLocalized("Dismiss warning"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ToolbarContentBuilder
    private var loadingToolbarItem: some ToolbarContent {
        if store.isLoading {
            ToolbarItem(placement: .automatic) {
                ProgressView()
            }
        }
    }

    @ViewBuilder
    private func destination(for route: HTVNavigationRoute) -> some View {
        switch route {
        case let .channels(selection):
            ChannelListView(store: store, selection: selection) { channel, filteredList in
                play(channel, in: filteredList)
            }
            .navigationTitle(selection.displayTitle)
            .toolbar { refreshToolbarItem }
        case .groups:
            GroupPickerView(store: store) { selection in
                pushChannels(selection)
            }
            .navigationTitle(appLocalized("Groups"))
            .toolbar { refreshToolbarItem }
        }
    }

    @ToolbarContentBuilder
    private var refreshToolbarItem: some ToolbarContent {
        ToolbarItem(placement: refreshToolbarPlacement) {
            Button(appLocalized("Refresh Playlist"), systemImage: "arrow.clockwise") {
                Task { await store.refreshSelected() }
            }
            .help(appLocalized("Refresh Playlist"))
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
        #if os(iOS)
            if horizontalSizeClass == .regular {
                navigationPath.removeAll()
                splitRoute = .channels(selection)
                return
            }
        #endif
        navigationPath.append(.channels(selection))
    }

    private func openGroups() {
        #if os(iOS)
            if horizontalSizeClass == .regular {
                navigationPath.removeAll()
                splitRoute = .groups
                return
            }
        #endif
        navigationPath.append(.groups)
    }

    private func pushChannels(_ selection: PlaylistSelection) {
        navigationPath.append(.channels(selection))
    }

    private func play(_ channel: Channel, in list: [Channel]) {
        playerViewModel.play(channel, in: list)
    }
}

private enum HTVNavigationRoute: Hashable {
    case groups
    case channels(PlaylistSelection)
}
