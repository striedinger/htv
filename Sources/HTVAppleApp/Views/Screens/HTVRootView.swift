import SwiftUI
import HTVCore

public struct HTVRootView: View {
    @State private var store: PlaylistStore
    @State private var playerViewModel: PlayerViewModel
    @State private var isShowingSettings = false
    @State private var showChannelList = false

    public init(
        store: PlaylistStore = PlaylistStore(
            cacheStore: JSONPlaylistCacheStore(fileURL: PlaylistCacheFile.defaultURL()),
            preferencesStore: UserDefaultsPlaylistPreferencesStore()
        ),
        playerViewModel: PlayerViewModel = PlayerViewModel()
    ) {
        _store = State(initialValue: store)
        _playerViewModel = State(initialValue: playerViewModel)
    }

    public var body: some View {
        NavigationStack {
            SidebarSectionView(store: store, isShowingAddPlaylist: $isShowingSettings)
                .navigationTitle("HTV")
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        if store.isLoading { ProgressView() }
                    }
                }
                .navigationDestination(isPresented: $showChannelList) {
                    ChannelListView(store: store) { channel, filteredList in
                        playerViewModel.play(channel, in: filteredList)
                    }
                    .navigationTitle(store.selectedPlaylist?.title ?? "Channels")
                    .toolbar {
                        ToolbarItem(placement: .automatic) {
                            Button {
                                Task { await store.refreshSelected() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            #if os(iOS)
                            .keyboardShortcut("r", modifiers: .command)
                            #endif
                        }
                    }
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
        .onChange(of: store.selection) {
            if store.selection != nil {
                showChannelList = true
            }
        }
        .onChange(of: showChannelList) {
            if !showChannelList {
                store.selection = nil
            }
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
            #endif
        }
        #endif
        .preferredColorScheme(.dark)
    }
}
