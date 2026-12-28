import HTVCore
import SwiftUI
#if os(iOS)
    import UIKit
#endif

public struct SidebarSectionView: View {
    @Bindable private var store: PlaylistStore
    @Binding var isShowingAddPlaylist: Bool
    private let onEditPlaylist: (Playlist) -> Void
    private let onSelectChannels: (PlaylistSelection) -> Void
    private let onResumeChannel: (Channel, [Channel]) -> Void
    private let onShowGroups: () -> Void

    @State private var favoriteCountTask: Task<Void, Never>?
    @State private var cachedFavoriteCount = 0

    public init(
        store: PlaylistStore,
        isShowingAddPlaylist: Binding<Bool>,
        onEditPlaylist: @escaping (Playlist) -> Void = { _ in },
        onSelectChannels: @escaping (PlaylistSelection) -> Void,
        onResumeChannel: @escaping (Channel, [Channel]) -> Void,
        onShowGroups: @escaping () -> Void
    ) {
        self.store = store
        self.onEditPlaylist = onEditPlaylist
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

    private var otherRecentChannels: [Channel] {
        let resumableID = store.resumableChannel?.id
        return Array(store.recentChannels.filter { $0.id != resumableID }.prefix(6))
    }

    private var tileColumns: [GridItem] {
        #if os(tvOS)
            [
                GridItem(.flexible(), spacing: 28),
                GridItem(.flexible(), spacing: 28),
                GridItem(.flexible(), spacing: 28),
                GridItem(.flexible(), spacing: 28),
            ]
        #else
            [
                GridItem(.flexible(), spacing: 14),
                GridItem(.flexible(), spacing: 14),
            ]
        #endif
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: sectionSpacing) {
                if let playlist = store.selectedPlaylist {
                    heroWatchCard(playlist: playlist)
                    browseGrid(playlist: playlist)

                    if !otherRecentChannels.isEmpty {
                        recentlyWatchedStrip(channels: otherRecentChannels, playlist: playlist)
                    }
                } else if !store.isLoading {
                    emptyWelcomeCard
                }

                playlistsSection
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
        }
        .background(HTVAmbientBackground())
        .scrollIndicators(.hidden)
        #if os(tvOS)
            .focusSection()
        #endif
            .onChange(of: store.selectedPlaylistID) { scheduleFavoriteCountRecompute() }
            .onChange(of: store.loadedPlaylists.count) { scheduleFavoriteCountRecompute() }
            .onChange(of: store.selectedPlaylist?.loadedAt) { scheduleFavoriteCountRecompute() }
            .onChange(of: store.favoriteIDs) { scheduleFavoriteCountRecompute() }
            .task { scheduleFavoriteCountRecompute() }
            .onDisappear { favoriteCountTask?.cancel() }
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
}

private extension SidebarSectionView {
    @ViewBuilder
    func heroWatchCard(playlist: Playlist) -> some View {
        let heroChannel = store.resumableChannel ?? playlist.channels.first
        let isResuming = store.resumableChannel != nil

        if let channel = heroChannel {
            Button {
                dismissKeyboard()
                onResumeChannel(channel, playlist.channels)
            } label: {
                HStack(spacing: heroSpacing) {
                    ChannelArtworkView(channel: channel, size: heroArtworkSize)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(appLocalized(isResuming ? "CONTINUE WATCHING" : "START WATCHING"))
                            .font(.caption.weight(.bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(channel.name)
                            .font(heroTitleFont)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(channel.normalizedGroupTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .layoutPriority(1)

                    Spacer(minLength: 6)

                    Label(appLocalized("Watch"), systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .foregroundStyle(.white)
                        .background(Color.accentColor, in: .capsule)
                }
                .padding(heroPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect(cornerRadius: 28))
            }
            .buttonStyle(HTVGlassCardButtonStyle(cornerRadius: 28))
            .contextMenu {
                if isResuming {
                    Button {
                        Task { await store.clearLastPlayed() }
                    } label: {
                        Label(appLocalized("Clear Watch History"), systemImage: "xmark.circle")
                    }
                }
            }
        }
    }

    func browseGrid(playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(appLocalized("Watch"))

            GlassEffectContainer(spacing: 16) {
                LazyVGrid(columns: tileColumns, spacing: gridSpacing) {
                    browseTile(
                        title: appLocalized("All Channels"),
                        subtitle: playlist.channels.count == 1
                            ? appLocalized("1 channel")
                            : appLocalized("\(playlist.channels.count) channels"),
                        systemImage: "tv.fill",
                        tint: .blue
                    ) {
                        dismissKeyboard()
                        onSelectChannels(.all)
                    }

                    browseTile(
                        title: appLocalized("Favorites"),
                        subtitle: cachedFavoriteCount == 1
                            ? appLocalized("1 channel")
                            : appLocalized("\(cachedFavoriteCount) channels"),
                        systemImage: "heart.fill",
                        tint: .pink
                    ) {
                        dismissKeyboard()
                        onSelectChannels(.favorites)
                    }

                    browseTile(
                        title: appLocalized("Groups"),
                        subtitle: store.groupSummaries.count == 1
                            ? appLocalized("1 group")
                            : appLocalized("\(store.groupSummaries.count) groups"),
                        systemImage: "folder.fill",
                        tint: .cyan
                    ) {
                        dismissKeyboard()
                        onShowGroups()
                    }

                    browseTile(
                        title: appLocalized("Favorite Groups"),
                        subtitle: favoriteGroupCount == 1
                            ? appLocalized("1 group")
                            : appLocalized("\(favoriteGroupCount) groups"),
                        systemImage: "star.fill",
                        tint: .yellow
                    ) {
                        dismissKeyboard()
                        onSelectChannels(.favoriteGroups)
                    }
                }
            }
        }
    }

    func browseTile(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: systemImage)
                    .font(tileIconFont)
                    .foregroundStyle(tint)
                    .frame(width: tileIconBadgeSize, height: tileIconBadgeSize)
                    .background(tint.opacity(0.18), in: .circle)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(tileTitleFont)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .padding(tilePadding)
            .frame(maxWidth: .infinity, minHeight: tileMinHeight, alignment: .leading)
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(HTVGlassCardButtonStyle(cornerRadius: 24))
    }

    func recentlyWatchedStrip(channels: [Channel], playlist: Playlist) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(appLocalized("Recently Watched"))

            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 14) {
                    LazyHStack(spacing: 14) {
                        ForEach(channels) { channel in
                            Button {
                                dismissKeyboard()
                                onResumeChannel(channel, playlist.channels)
                            } label: {
                                HStack(spacing: 12) {
                                    ChannelArtworkView(channel: channel, size: recentArtworkSize)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(channel.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(channel.normalizedGroupTitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(minWidth: recentCardWidth, alignment: .leading)
                                .contentShape(.rect(cornerRadius: 20))
                            }
                            .buttonStyle(HTVGlassCardButtonStyle(cornerRadius: 20))
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    var playlistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                sectionHeader(appLocalized("Playlists"))
                Spacer()
                Button {
                    isShowingAddPlaylist = true
                } label: {
                    Label(appLocalized("Add Playlist"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.glass)
                #if os(iOS)
                    .keyboardShortcut("n", modifiers: .command)
                #endif
            }

            GlassEffectContainer(spacing: 12) {
                VStack(spacing: 12) {
                    ForEach(store.loadedPlaylists) { playlist in
                        playlistCard(playlist)
                    }
                }
            }
        }
    }

    func playlistCard(_ playlist: Playlist) -> some View {
        let isSelected = store.selectedPlaylistID == playlist.id

        return Button {
            store.selectPlaylist(playlist.id)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: playlistIcon(for: playlist.source.kind))
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 42, height: 42)
                    .background(
                        (isSelected ? Color.accentColor : Color.secondary).opacity(0.16),
                        in: .circle
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(playlist.channels.count == 1
                        ? appLocalized("1 channel")
                        : appLocalized("\(playlist.channels.count) channels"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel(appLocalized("Active Playlist"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(HTVGlassCardButtonStyle(cornerRadius: 22, isHighlighted: isSelected))
        .contextMenu {
            Button {
                onEditPlaylist(playlist)
            } label: {
                Label(appLocalized("Edit Playlist"), systemImage: "pencil")
            }

            Button(role: .destructive) {
                Task { await store.removePlaylist(id: playlist.id) }
            } label: {
                Label(appLocalized("Remove Playlist"), systemImage: "trash")
            }
        }
    }

    var emptyWelcomeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(appLocalized("Welcome to HTV"))
                .font(.title2.weight(.bold))
            Text(appLocalized("Add a playlist link or account to start watching live TV."))
                .font(.body)
                .foregroundStyle(.secondary)
            Button {
                isShowingAddPlaylist = true
            } label: {
                Label(appLocalized("Add Your First Playlist"), systemImage: "plus")
                    .font(.headline)
            }
            .buttonStyle(.glassProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.primary)
    }

    func playlistIcon(for kind: PlaylistSourceKind) -> String {
        switch kind {
        case .xtream: "server.rack"
        case .pasted: "doc.text"
        case .demo: "play.rectangle"
        case .remote: "list.bullet"
        }
    }

    func dismissKeyboard() {
        #if os(iOS)
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }

    static func metric<T>(tvOS: T, ios: T) -> T {
        #if os(tvOS)
            tvOS
        #else
            ios
        #endif
    }

    var sectionSpacing: CGFloat { Self.metric(tvOS: 40, ios: 24) }
    var horizontalPadding: CGFloat { Self.metric(tvOS: 48, ios: 18) }
    var verticalPadding: CGFloat { Self.metric(tvOS: 32, ios: 16) }
    var heroSpacing: CGFloat { Self.metric(tvOS: 24, ios: 14) }
    var heroArtworkSize: CGFloat { Self.metric(tvOS: 96, ios: 64) }
    var heroTitleFont: Font { Self.metric(tvOS: .title2.weight(.bold), ios: .title3.weight(.bold)) }
    var heroPadding: CGFloat { Self.metric(tvOS: 28, ios: 18) }
    var gridSpacing: CGFloat { Self.metric(tvOS: 24, ios: 14) }
    var tileIconFont: Font { Self.metric(tvOS: .title2.weight(.semibold), ios: .title3.weight(.semibold)) }
    var tileIconBadgeSize: CGFloat { Self.metric(tvOS: 54, ios: 40) }
    var tileTitleFont: Font { Self.metric(tvOS: .title3.weight(.semibold), ios: .headline) }
    var tilePadding: CGFloat { Self.metric(tvOS: 24, ios: 16) }
    var tileMinHeight: CGFloat { Self.metric(tvOS: 164, ios: 112) }
    var recentArtworkSize: CGFloat { Self.metric(tvOS: 64, ios: 44) }
    var recentCardWidth: CGFloat { Self.metric(tvOS: 320, ios: 210) }
}
