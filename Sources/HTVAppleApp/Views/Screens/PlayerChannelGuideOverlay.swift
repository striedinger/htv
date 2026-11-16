#if os(iOS)
    import HTVCore
    import SwiftUI

    struct PlayerChannelGuideOverlay: View {
        let channels: [Channel]
        let currentChannelID: UUID?
        let currentChannelName: String?
        let onSelect: (Channel) -> Void
        let onDismiss: () -> Void

        var body: some View {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35)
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
                        Text("Channels")
                            .font(.headline)
                        if let currentChannelName {
                            Text("Now playing \(currentChannelName)")
                                .font(.caption)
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

                ScrollViewReader { proxy in
                    List(channels) { channel in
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
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onAppear {
                        scrollToCurrentChannel(proxy)
                    }
                    .onChange(of: currentChannelID) {
                        scrollToCurrentChannel(proxy)
                    }
                }
            }
            .padding(20)
            .frame(height: 420, alignment: .topLeading)
            .glassEffect(.regular, in: .rect(cornerRadius: 32))
            .padding(12)
        }

        private func scrollToCurrentChannel(_ proxy: ScrollViewProxy) {
            guard let id = currentChannelID else { return }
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
                    Image(systemName: "play.fill")
                        .foregroundStyle(.green)
                        .opacity(isCurrent ? 1 : 0)
                        .frame(width: 24)
                        .accessibilityHidden(!isCurrent)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.name)
                            .lineLimit(1)
                        Text(channel.normalizedGroupTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(isFocused ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .focusable()
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
        }
    }
#endif
