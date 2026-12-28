#if os(iOS)
    import HTVCore
    import SwiftUI

    struct PlayerChannelGuideOverlay: View {
        let channels: [Channel]
        let currentChannelID: UUID?
        let currentChannelName: String?
        let onSelect: (Channel) -> Void
        let onDismiss: () -> Void

        private static let pageSize = 200

        @State private var searchText = ""
        @State private var visibleCount = PlayerChannelGuideOverlay.pageSize

        private var filteredChannels: [Channel] {
            let query = searchText.htvSearchQuery
            guard !query.isEmpty else { return channels }
            return channels.filter { $0.nameLowercased.contains(query) }
        }

        private var displayedChannels: ArraySlice<Channel> {
            filteredChannels.prefix(visibleCount)
        }

        var body: some View {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .onTapGesture {
                        onDismiss()
                    }

                guidePanel
            }
            .transition(.opacity)
        }

        private var guidePanel: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(appLocalized("Channels"))
                            .font(.title3.weight(.semibold))
                        if let currentChannelName {
                            Text(appLocalized("Now playing: \(currentChannelName)"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    Button(role: .close) {
                        onDismiss()
                    }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                }

                if channels.count > 12 {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField(appLocalized("Search channels"), text: $searchText)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                }

                ScrollViewReader { proxy in
                    List {
                        ForEach(displayedChannels) { channel in
                            PlayerChannelGuideRow(
                                channel: channel,
                                isCurrent: channel.id == currentChannelID
                            ) {
                                onSelect(channel)
                            }
                            .id(channel.id)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }

                        if visibleCount < filteredChannels.count {
                            Color.clear
                                .frame(height: 1)
                                .listRowBackground(Color.clear)
                                .onAppear {
                                    visibleCount += Self.pageSize
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onAppear {
                        scrollToCurrentChannel(proxy)
                    }
                    .onChange(of: currentChannelID) {
                        scrollToCurrentChannel(proxy)
                    }
                    .onChange(of: searchText) {
                        visibleCount = Self.pageSize
                    }
                }
            }
            .padding(20)
            .frame(height: 460, alignment: .topLeading)
            .glassEffect(.regular, in: .rect(cornerRadius: 32))
            .padding(12)
        }

        private func scrollToCurrentChannel(_ proxy: ScrollViewProxy) {
            guard searchText.htvSearchQuery.isEmpty,
                  let id = currentChannelID else { return }
            if let index = channels.firstIndex(where: { $0.id == id }), index >= visibleCount {
                visibleCount = index + Self.pageSize
            }
            Task { @MainActor in
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private struct PlayerChannelGuideRow: View {
        let channel: Channel
        let isCurrent: Bool
        let action: () -> Void

        @FocusState private var isFocused: Bool

        var body: some View {
            Button(action: action) {
                HStack(spacing: 12) {
                    ChannelArtworkView(channel: channel, size: 42)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.name)
                            .font(.headline)
                            .lineLimit(1)
                        Text(channel.normalizedGroupTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if isCurrent {
                        Image(systemName: "play.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel(appLocalized("Now Playing"))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    isFocused ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: 14)
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .focusable()
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
        }
    }
#endif
