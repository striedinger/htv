import Foundation

extension PlaylistStore {
    public func refreshSelected() async {
        guard let playlist = selectedPlaylist,
              let source = configuredSources.first(where: { $0.id == playlist.sourceID })
        else { return }

        activeOperations += 1
        warningMessage = nil
        lastErrorDescription = nil
        defer { activeOperations -= 1 }

        await refreshPlaylist(source: source, existingID: playlist.id)
    }

    public func refreshAll() async {
        await refresh(configuredSources)
    }

    /// Refreshes sources whose cached playlist is missing or older than `stalenessInterval`, so long-lived
    /// sessions (especially on Apple TV) pick up provider changes without a manual refresh.
    public func refreshStaleSources(now: Date = .now) async {
        guard !isLoading else { return }
        let staleSources = configuredSources.filter { source in
            guard let playlist = loadedPlaylists.first(where: { $0.sourceID == source.id }) else { return true }
            return now.timeIntervalSince(playlist.loadedAt) > Self.stalenessInterval
        }
        guard !staleSources.isEmpty else { return }
        await refresh(staleSources)
    }

    private func refresh(_ sources: [PlaylistSource]) async {
        activeOperations += 1
        warningMessage = nil
        lastErrorDescription = nil
        defer { activeOperations -= 1 }

        for source in sources {
            let existingID = loadedPlaylists.first { $0.sourceID == source.id }?.id
            await refreshPlaylist(source: source, existingID: existingID)
        }
    }

    private func refreshPlaylist(source: PlaylistSource, existingID: UUID?) async {
        var playlist: Playlist
        do {
            playlist = try await loader.loadPlaylist(from: source)
        } catch {
            if existingID != nil {
                warningMessage = coreLocalized("Could not refresh \(source.displayName). Showing saved channels.")
            }
            lastErrorDescription = error.localizedDescription
            return
        }

        let snapshot = snapshot()
        do {
            playlist.sourceID = source.id
            if let existingID {
                playlist.id = existingID
                if let index = loadedPlaylists.firstIndex(where: { $0.id == existingID }) {
                    playlist.title = loadedPlaylists[index].title
                    migrateChannelReferences(from: loadedPlaylists[index], to: playlist)
                    loadedPlaylists[index] = playlist
                } else {
                    loadedPlaylists.append(playlist)
                }
            } else {
                loadedPlaylists.append(playlist)
            }
            try await saveAll()
        } catch {
            restore(snapshot)
            lastErrorDescription = error.localizedDescription
            try? await saveAll()
        }
    }

    public func toggleFavorite(_ channel: Channel) async {
        let oldFavoriteIDs = favoriteIDs
        if favoriteIDs.contains(channel.id) {
            favoriteIDs.remove(channel.id)
        } else {
            favoriteIDs.insert(channel.id)
        }

        do {
            try await savePreferences()
        } catch {
            favoriteIDs = oldFavoriteIDs
            lastErrorDescription = error.localizedDescription
        }
    }

    public func isFavorite(_ channel: Channel) -> Bool {
        favoriteIDs.contains(channel.id)
    }

    public func toggleFavoriteGroup(title: String) async {
        let oldGlobal = globalFavoriteGroupTitles
        let oldBySource = favoriteGroupsBySource
        let normalizedTitle = Self.normalizedGroupTitle(title)
        var current = favoriteGroupTitles
        if current.contains(normalizedTitle) {
            current.remove(normalizedTitle)
        } else {
            current.insert(normalizedTitle)
        }
        favoriteGroupTitles = current

        do {
            try await savePreferences()
        } catch {
            globalFavoriteGroupTitles = oldGlobal
            favoriteGroupsBySource = oldBySource
            lastErrorDescription = error.localizedDescription
        }
    }

    public func isFavoriteGroup(title: String) -> Bool {
        favoriteGroupTitles.contains(Self.normalizedGroupTitle(title))
    }

    public func recordLastPlayed(_ channel: Channel) async {
        guard let selectedPlaylistID else { return }
        let oldPlaylistID = lastPlayedPlaylistID
        let oldChannelID = lastPlayedChannelID
        let oldRecent = recentChannelIDs

        lastPlayedPlaylistID = selectedPlaylistID
        lastPlayedChannelID = channel.id
        recentChannelIDs.removeAll { $0 == channel.id }
        recentChannelIDs.insert(channel.id, at: 0)
        if recentChannelIDs.count > Self.maxRecentChannels {
            recentChannelIDs = Array(recentChannelIDs.prefix(Self.maxRecentChannels))
        }

        do {
            try await savePreferences()
        } catch {
            lastPlayedPlaylistID = oldPlaylistID
            lastPlayedChannelID = oldChannelID
            recentChannelIDs = oldRecent
            lastErrorDescription = error.localizedDescription
        }
    }

    public func clearLastPlayed() async {
        let oldPlaylistID = lastPlayedPlaylistID
        let oldChannelID = lastPlayedChannelID
        let oldRecent = recentChannelIDs
        lastPlayedPlaylistID = nil
        lastPlayedChannelID = nil
        recentChannelIDs = []

        do {
            try await savePreferences()
        } catch {
            lastPlayedPlaylistID = oldPlaylistID
            lastPlayedChannelID = oldChannelID
            recentChannelIDs = oldRecent
            lastErrorDescription = error.localizedDescription
        }
    }

    public func clearAll() async {
        do {
            try await cacheStore.clear()
            try await preferencesStore.clear()
            loadedPlaylists = []
            configuredSources = []
            selectedPlaylistID = nil
            favoriteIDs = []
            globalFavoriteGroupTitles = []
            favoriteGroupsBySource = [:]
            lastPlayedPlaylistID = nil
            lastPlayedChannelID = nil
            recentChannelIDs = []
            selection = nil
            searchText = ""
            groupSearchText = ""
            warningMessage = nil
            lastErrorDescription = nil
        } catch {
            lastErrorDescription = error.localizedDescription
        }
    }

    func saveAll() async throws {
        try await savePreferences()
        try await saveCache()
    }

    func saveCache() async throws {
        let cache = PlaylistCache(playlists: loadedPlaylists)
        try await cacheStore.save(cache)
    }

    func savePreferences() async throws {
        let sortedBySource = favoriteGroupsBySource.mapValues { titles in
            titles.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
        let prefs = PlaylistPreferences(
            sources: configuredSources,
            selectedPlaylistID: selectedPlaylistID,
            favoriteIDs: Array(favoriteIDs).sorted { $0.uuidString < $1.uuidString },
            favoriteGroupTitles: globalFavoriteGroupTitles.sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            },
            favoriteGroupsBySource: sortedBySource,
            lastPlayedPlaylistID: lastPlayedPlaylistID,
            lastPlayedChannelID: lastPlayedChannelID,
            recentChannelIDs: recentChannelIDs
        )
        try await preferencesStore.save(prefs)
    }

    static func normalizedGroupTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Ungrouped" : trimmed
    }

    func migrateChannelReferences(from oldPlaylist: Playlist, to newPlaylist: Playlist) {
        let newIDs = Set(newPlaylist.channels.map(\.id))
        let newChannelsByIdentity = Dictionary(
            newPlaylist.channels.map { (Self.channelIdentity($0), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var remappedIDs: [UUID: UUID] = [:]
        for oldChannel in oldPlaylist.channels {
            if newIDs.contains(oldChannel.id) {
                remappedIDs[oldChannel.id] = oldChannel.id
            } else if let matched = newChannelsByIdentity[Self.channelIdentity(oldChannel)] {
                remappedIDs[oldChannel.id] = matched.id
            }
        }

        for oldChannel in oldPlaylist.channels where favoriteIDs.remove(oldChannel.id) != nil {
            if let mappedID = remappedIDs[oldChannel.id] {
                favoriteIDs.insert(mappedID)
            }
        }

        let oldIDs = Set(oldPlaylist.channels.map(\.id))
        recentChannelIDs = recentChannelIDs.compactMap { id in
            guard oldIDs.contains(id) else { return id }
            return remappedIDs[id]
        }

        if lastPlayedPlaylistID == oldPlaylist.id, let lastPlayedChannelID {
            self.lastPlayedChannelID = remappedIDs[lastPlayedChannelID]
            if self.lastPlayedChannelID == nil {
                lastPlayedPlaylistID = nil
            }
        }
    }

    private static func channelIdentity(_ channel: Channel) -> String {
        if let xtreamID = channel.metadata["xtreamStreamID"], !xtreamID.isEmpty {
            return "xtream:\(xtreamID)"
        }
        let tvgID = channel.tvgID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return tvgID.isEmpty ? channel.streamURL.absoluteString : "tvg-id:\(tvgID)"
    }

    func snapshot() -> StoreSnapshot {
        StoreSnapshot(
            loadedPlaylists: loadedPlaylists,
            configuredSources: configuredSources,
            selectedPlaylistID: selectedPlaylistID,
            selection: selection,
            favoriteIDs: favoriteIDs,
            globalFavoriteGroupTitles: globalFavoriteGroupTitles,
            favoriteGroupsBySource: favoriteGroupsBySource,
            lastPlayedPlaylistID: lastPlayedPlaylistID,
            lastPlayedChannelID: lastPlayedChannelID,
            recentChannelIDs: recentChannelIDs
        )
    }

    func restore(_ snapshot: StoreSnapshot) {
        loadedPlaylists = snapshot.loadedPlaylists
        configuredSources = snapshot.configuredSources
        selectedPlaylistID = snapshot.selectedPlaylistID
        selection = snapshot.selection
        favoriteIDs = snapshot.favoriteIDs
        globalFavoriteGroupTitles = snapshot.globalFavoriteGroupTitles
        favoriteGroupsBySource = snapshot.favoriteGroupsBySource
        lastPlayedPlaylistID = snapshot.lastPlayedPlaylistID
        lastPlayedChannelID = snapshot.lastPlayedChannelID
        recentChannelIDs = snapshot.recentChannelIDs
    }
}

struct StoreSnapshot {
    let loadedPlaylists: [Playlist]
    let configuredSources: [PlaylistSource]
    let selectedPlaylistID: UUID?
    let selection: PlaylistSelection?
    let favoriteIDs: Set<UUID>
    let globalFavoriteGroupTitles: Set<String>
    let favoriteGroupsBySource: [UUID: Set<String>]
    let lastPlayedPlaylistID: UUID?
    let lastPlayedChannelID: UUID?
    let recentChannelIDs: [UUID]
}
