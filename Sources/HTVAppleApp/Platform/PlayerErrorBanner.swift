#if os(iOS) || os(tvOS)
    import UIKit

    final class PlayerErrorBanner: UIVisualEffectView {
        private let label = UILabel()
        private let displayDuration: Duration
        private var message: String?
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

            let stack = UIStackView(arrangedSubviews: [icon, label])
            stack.spacing = 12
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(stack)

            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
                stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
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

        /// SwiftUI calls into this on every representable update, so only animate when the message actually changes.
        func show(_ newMessage: String?) {
            guard newMessage != message else { return }
            message = newMessage
            dismissTask?.cancel()

            guard let newMessage else {
                hide()
                return
            }

            label.text = newMessage
            accessibilityLabel = newMessage
            UIAccessibility.post(notification: .announcement, argument: newMessage)
            transform = CGAffineTransform(translationX: 0, y: -80)
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4) {
                self.alpha = 1
                self.transform = .identity
            }
            dismissTask = Task { [weak self, displayDuration] in
                try? await Task.sleep(for: displayDuration)
                guard !Task.isCancelled else { return }
                self?.hide()
            }
        }

        private func hide() {
            UIView.animate(withDuration: 0.25) {
                self.alpha = 0
                self.transform = CGAffineTransform(translationX: 0, y: -80)
            }
        }
    }
#endif
