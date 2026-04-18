import SwiftUI

public struct EmptyStateView<Actions: View>: View {
    private let title: String
    private let message: String
    private let actions: Actions

    public init(
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv.music.note")
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            Text(title)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(.primary)

            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            actions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .background()
    }
}

public extension EmptyStateView where Actions == EmptyView {
    init(title: String, message: String) {
        self.init(title: title, message: message) { EmptyView() }
    }
}
