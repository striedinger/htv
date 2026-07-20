import SwiftUI
import HTVCore

struct PlayerChannelGuideOverlay: View {
    let channels: [Channel]
    let currentChannelID: UUID?
    let currentChannelName: String?
    let onSelect: (Channel) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: tvValue(.trailing, ios: .bottom)) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    onDismiss()
                }

            guidePanel
        }
        .transition(.opacity)
        #if os(tvOS)
        .onExitCommand {
            onDismiss()
        }
        #endif
    }

    private var guidePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Channels")
                        .font(tvValue(.title2.weight(.semibold), ios: .headline))
                    if let currentChannelName {
                        Text("Now playing \(currentChannelName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(tvValue(.title2, ios: .title3))
                }
                #if os(iOS)
                .buttonStyle(.plain)
                #endif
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
                    #if os(iOS)
                    .listRowSeparator(.hidden)
                    #endif
                }
                .listStyle(.plain)
                #if os(iOS)
                .scrollContentBackground(.hidden)
                #else
                .focusSection()
                #endif
                .onAppear {
                    scrollToCurrentChannel(proxy)
                }
                .onChange(of: currentChannelID) {
                    scrollToCurrentChannel(proxy)
                }
            }
        }
        .padding(tvValue(32, ios: 20))
        .frame(
            width: tvValue(520, ios: nil),
            height: tvValue(nil, ios: 420),
            alignment: .topLeading
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: tvValue(28, ios: 24), style: .continuous))
        .padding(tvValue(48, ios: 16))
    }

    private func scrollToCurrentChannel(_ proxy: ScrollViewProxy) {
        guard let id = currentChannelID else { return }
        Task { @MainActor in
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private func tvValue<T>(_ tv: T, ios: T) -> T {
        #if os(tvOS)
        tv
        #else
        ios
        #endif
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
                Image(systemName: isCurrent ? "play.fill" : "circle")
                    .foregroundStyle(isCurrent ? .green : .clear)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(channel.name)
                        .lineLimit(1)
                    Text(channel.normalizedGroupTitle)
                        .font(.caption)
                        .foregroundStyle(isFocused ? Color.black.opacity(0.7) : .secondary)
                        .lineLimit(1)
                }

                Spacer()
            }
            .foregroundStyle(isFocused ? .black : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isFocused ? Color.white : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        #if os(iOS)
        .focusable()
        #endif
    }
}
