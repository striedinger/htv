import HTVCore
import Kingfisher
import SwiftUI

private enum ArtworkCacheConfigurator {
    static let configureOnce: Void = {
        let cache = ImageCache.default
        cache.memoryStorage.config.totalCostLimit = 50 * 1024 * 1024
        cache.diskStorage.config.sizeLimit = 100 * 1024 * 1024
        cache.diskStorage.config.expiration = .days(14)
    }()
}

public struct ChannelArtworkView: View {
    private let channel: Channel
    private let size: CGFloat
    @Environment(\.displayScale) private var displayScale

    public init(channel: Channel, size: CGFloat = 80) {
        _ = ArtworkCacheConfigurator.configureOnce
        self.channel = channel
        self.size = size
    }

    public var body: some View {
        Group {
            if let logoURL = channel.logoURL {
                KFImage(logoURL)
                    .placeholder { placeholder }
                    .downsampling(size: CGSize(width: size, height: size))
                    .scaleFactor(displayScale)
                    .cancelOnDisappear(true)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(.quaternary)
            .overlay {
                Text(channel.name.prefix(1))
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(.primary)
            }
    }
}
