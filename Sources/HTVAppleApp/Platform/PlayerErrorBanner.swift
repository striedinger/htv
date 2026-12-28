#if os(iOS) || os(tvOS)
    import UIKit

    final class PlayerErrorBanner: UIVisualEffectView {
        var onRetry: (() -> Void)?

        private let label = UILabel()
        private let retryButton = UIButton(type: .system)
        private let displayDuration: Duration
        private var message: String?
        private var isRetryVisible = false
        private var dismissTask: Task<Void, Never>?

        init(textStyle: UIFont.TextStyle, displayDuration: Duration) {
            self.displayDuration = displayDuration
            super.init(effect: UIGlassEffect(style: .regular))
            cornerConfiguration = .capsule()
            alpha = 0
            isUserInteractionEnabled = false

            let icon = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
            icon.tintColor = .systemYellow
            icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: textStyle)
            icon.setContentHuggingPriority(.required, for: .horizontal)
            icon.setContentCompressionResistancePriority(.required, for: .horizontal)

            label.font = .preferredFont(forTextStyle: textStyle)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .label
            label.numberOfLines = 3

            var buttonConfig = UIButton.Configuration.filled()
            buttonConfig.title = appLocalized("Try Again")
            buttonConfig.cornerStyle = .capsule
            buttonConfig.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
            retryButton.configuration = buttonConfig
            retryButton.isHidden = true
            retryButton.setContentHuggingPriority(.required, for: .horizontal)
            retryButton.setContentCompressionResistancePriority(.required, for: .horizontal)
            retryButton.addTarget(self, action: #selector(handleRetry), for: .primaryActionTriggered)

            let stack = UIStackView(arrangedSubviews: [icon, label, retryButton])
            stack.spacing = 14
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(stack)

            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
                stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22),
                stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
                stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
            ])
        }

        @available(*, unavailable) required init?(coder _: NSCoder) {
            fatalError()
        }

        deinit {
            dismissTask?.cancel()
        }

        func install(in overlay: UIView, topInset: CGFloat, sideInset: CGFloat) {
            guard superview !== overlay else { return }
            translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(self)
            NSLayoutConstraint.activate([
                centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: topInset),
                leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: sideInset),
                trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -sideInset),
            ])
        }

        /// SwiftUI calls into this on every representable update, so only animate when the message or retry state changes.
        func show(_ newMessage: String?, canRetry: Bool = false) {
            guard newMessage != message || canRetry != isRetryVisible else { return }
            let wasHidden = message == nil
            message = newMessage
            isRetryVisible = canRetry
            dismissTask?.cancel()

            guard let newMessage else {
                hide()
                return
            }

            label.text = newMessage
            retryButton.isHidden = !canRetry
            isUserInteractionEnabled = canRetry
            accessibilityLabel = newMessage
            UIAccessibility.post(notification: .announcement, argument: newMessage)

            if wasHidden {
                transform = CGAffineTransform(translationX: 0, y: -80)
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4) {
                    self.alpha = 1
                    self.transform = .identity
                }
            }

            guard !canRetry else { return }
            dismissTask = Task { [weak self, displayDuration] in
                try? await Task.sleep(for: displayDuration)
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }

        @objc private func handleRetry() {
            onRetry?()
        }

        private func hide() {
            isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.25) {
                self.alpha = 0
                self.transform = CGAffineTransform(translationX: 0, y: -80)
            }
        }
    }
#endif
