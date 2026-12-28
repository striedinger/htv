#if os(iOS)
    import AVKit
    import SwiftUI

    public final class PlayerPresentationHostVC: UIViewController {
        var onReadyToPresent: ((PlayerPresentationHostVC) -> Void)?

        override public func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onReadyToPresent?(self)
        }
    }

    final class KeyboardPlayerVC: AVPlayerViewController {
        var onPrevious: (() -> Void)?
        var onNext: (() -> Void)?
        var onSeekToLive: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            flashControls()
        }

        override var keyCommands: [UIKeyCommand]? {
            [
                UIKeyCommand(
                    action: #selector(handlePrevious),
                    input: UIKeyCommand.inputUpArrow,
                    modifierFlags: [],
                    discoverabilityTitle: appLocalized("Previous Channel")
                ),
                UIKeyCommand(
                    action: #selector(handleNext),
                    input: UIKeyCommand.inputDownArrow,
                    modifierFlags: [],
                    discoverabilityTitle: appLocalized("Next Channel")
                ),
                UIKeyCommand(
                    action: #selector(handleLive),
                    input: "l",
                    modifierFlags: [],
                    discoverabilityTitle: appLocalized("Jump to Live")
                ),
            ]
        }

        @objc private func handlePrevious() {
            onPrevious?(); flashControls()
        }

        @objc private func handleNext() {
            onNext?(); flashControls()
        }

        func flashControls() {
            showsPlaybackControls = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.showsPlaybackControls = true
            }
        }

        @objc private func handleLive() {
            onSeekToLive?()
        }
    }

    final class ChannelSwipeContainerVC: UIViewController {
        let playerVC: KeyboardPlayerVC
        var onNext: (() -> Void)?
        var onPrevious: (() -> Void)?
        var onWillDismiss: (() -> Void)?
        var onDismissed: (() -> Void)?
        var nextChannelInfo: (() -> (name: String, group: String)?)?
        var previousChannelInfo: (() -> (name: String, group: String)?)?
        var isInPictureInPicture = false

        private var previewView: UIView?
        private var channelGuideHost: UIHostingController<PlayerChannelGuideOverlay>?
        private let channelBar = UIStackView()
        private let previousButton = UIButton(type: .system)
        private let guideButton = UIButton(type: .system)
        private let nextButton = UIButton(type: .system)
        private weak var playerViewModel: PlayerViewModel?
        private var guideState: GuideState?
        private var swipeDirection: SwipeDirection = .none

        private struct GuideState: Equatable {
            let channelListRevision: Int
            let currentChannelID: UUID?
        }

        enum SwipeDirection { case none, upward, downward }

        init(playerVC: KeyboardPlayerVC) {
            self.playerVC = playerVC
            super.init(nibName: nil, bundle: nil)
            modalPresentationStyle = .fullScreen
        }

        @available(*, unavailable) required init?(coder _: NSCoder) {
            fatalError()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed, !isInPictureInPicture {
                onDismissed?()
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if isBeingDismissed, !isInPictureInPicture {
                onWillDismiss?()
            }
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            view.clipsToBounds = true

            addChild(playerVC)
            playerVC.view.frame = view.bounds
            playerVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(playerVC.view)
            playerVC.didMove(toParent: self)

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            view.addGestureRecognizer(pan)

            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.35
            view.addGestureRecognizer(longPress)

            setupGuideButton()
        }

        private func setupGuideButton() {
            var prevConfig = UIButton.Configuration.glass()
            prevConfig.image = UIImage(systemName: "chevron.up")
            prevConfig.cornerStyle = .capsule
            prevConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
            previousButton.configuration = prevConfig
            previousButton.addTarget(self, action: #selector(handlePreviousTap), for: .primaryActionTriggered)
            previousButton.accessibilityLabel = appLocalized("Previous Channel")

            var guideConfig = UIButton.Configuration.glass()
            guideConfig.title = appLocalized("Channels")
            guideConfig.image = UIImage(systemName: "list.bullet")
            guideConfig.imagePadding = 8
            guideConfig.cornerStyle = .capsule
            guideConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
            guideButton.configuration = guideConfig
            guideButton.addTarget(self, action: #selector(handleGuideButtonTap), for: .primaryActionTriggered)
            guideButton.accessibilityLabel = appLocalized("Open Channel List")

            var nextConfig = UIButton.Configuration.glass()
            nextConfig.image = UIImage(systemName: "chevron.down")
            nextConfig.cornerStyle = .capsule
            nextConfig.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
            nextButton.configuration = nextConfig
            nextButton.addTarget(self, action: #selector(handleNextTap), for: .primaryActionTriggered)
            nextButton.accessibilityLabel = appLocalized("Next Channel")

            channelBar.axis = .horizontal
            channelBar.spacing = 8
            channelBar.alignment = .center
            channelBar.translatesAutoresizingMaskIntoConstraints = false
            channelBar.addArrangedSubview(previousButton)
            channelBar.addArrangedSubview(guideButton)
            channelBar.addArrangedSubview(nextButton)
            view.addSubview(channelBar)

            NSLayoutConstraint.activate([
                channelBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
                channelBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -68),
            ])
        }

        @objc private func handlePreviousTap() {
            onPrevious?()
            playerVC.flashControls()
        }

        @objc private func handleNextTap() {
            onNext?()
            playerVC.flashControls()
        }

        @objc private func handleGuideButtonTap() {
            showChannelGuide()
        }

        override var keyCommands: [UIKeyCommand]? {
            [
                UIKeyCommand(
                    action: #selector(handleEscape),
                    input: UIKeyCommand.inputEscape,
                    modifierFlags: [],
                    discoverabilityTitle: appLocalized("Close Player")
                ),
            ]
        }

        override var canBecomeFirstResponder: Bool {
            true
        }

        @objc private func handleEscape() {
            if channelGuideHost?.view.isHidden == false {
                hideChannelGuide()
            } else {
                dismiss(animated: true)
            }
        }

        func updateChannelGuide(playerViewModel: PlayerViewModel) {
            self.playerViewModel = playerViewModel
            channelBar.isHidden = playerViewModel.channelList.count <= 1 || channelGuideHost?.view.isHidden == false
            previousButton.isEnabled = playerViewModel.hasPrevious
            nextButton.isEnabled = playerViewModel.hasNext
            let state = GuideState(
                channelListRevision: playerViewModel.channelListRevision,
                currentChannelID: playerViewModel.currentChannel?.id
            )
            guard state != guideState else { return }
            guideState = state
            channelGuideHost?.rootView = makeChannelGuideOverlay(playerViewModel: playerViewModel)
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began else { return }
            showChannelGuide()
        }

        private func showChannelGuide() {
            guard let playerViewModel,
                  !playerViewModel.channelList.isEmpty else { return }

            let host = channelGuideHost ?? UIHostingController(
                rootView: makeChannelGuideOverlay(playerViewModel: playerViewModel)
            )

            if channelGuideHost == nil {
                host.view.backgroundColor = .clear
                host.view.translatesAutoresizingMaskIntoConstraints = false
                addChild(host)
                view.addSubview(host.view)
                NSLayoutConstraint.activate([
                    host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                    host.view.topAnchor.constraint(equalTo: view.topAnchor),
                    host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                ])
                host.didMove(toParent: self)
                channelGuideHost = host
            }

            host.rootView = makeChannelGuideOverlay(playerViewModel: playerViewModel)
            view.bringSubviewToFront(host.view)
            channelBar.isHidden = true
            host.view.alpha = 0
            host.view.isHidden = false
            UIView.animate(withDuration: 0.2) {
                host.view.alpha = 1
            }
        }

        private func hideChannelGuide() {
            guard let host = channelGuideHost else { return }
            UIView.animate(withDuration: 0.18) {
                host.view.alpha = 0
            } completion: { _ in
                host.view.isHidden = true
                self.channelBar.isHidden = (self.playerViewModel?.channelList.count ?? 0) <= 1
            }
        }

        private func makeChannelGuideOverlay(playerViewModel: PlayerViewModel) -> PlayerChannelGuideOverlay {
            let channels = playerViewModel.channelList
            return PlayerChannelGuideOverlay(
                channels: channels,
                currentChannelID: playerViewModel.currentChannel?.id,
                currentChannelName: playerViewModel.currentChannel?.name,
                onSelect: { [weak playerViewModel] channel in
                    Task { @MainActor in
                        playerViewModel?.play(channel, in: channels)
                    }
                },
                onDismiss: { [weak self] in
                    self?.hideChannelGuide()
                }
            )
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard channelGuideHost?.view.isHidden != false else { return }
            let translation = gesture.translation(in: view)

            switch gesture.state {
            case .began:
                swipeDirection = .none
                playerVC.showsPlaybackControls = false
                channelBar.isHidden = true

            case .changed:
                handlePanChanged(translation)

            case .ended, .cancelled:
                handlePanEnded(translation: translation, velocity: gesture.velocity(in: view))

            default:
                break
            }
        }
    }

    private extension ChannelSwipeContainerVC {
        func handlePanChanged(_ translation: CGPoint) {
            guard abs(translation.y) > abs(translation.x) else { return }

            let newDirection: SwipeDirection = translation.y < 0 ? .upward : .downward
            let targetInfo = targetChannelInfo(for: newDirection)

            if newDirection != swipeDirection {
                previewView?.removeFromSuperview()
                previewView = nil
                swipeDirection = newDirection
            }

            if previewView == nil, let info = targetInfo {
                let preview = makePreviewView(name: info.name, group: info.group)
                preview.frame = view.bounds
                let startY: CGFloat = newDirection == .upward ? view.bounds.height : -view.bounds.height
                preview.transform = CGAffineTransform(translationX: 0, y: startY)
                view.insertSubview(preview, belowSubview: playerVC.view)
                previewView = preview
            }

            if targetInfo != nil {
                playerVC.view.transform = CGAffineTransform(translationX: 0, y: translation.y)
                let baseY: CGFloat = swipeDirection == .upward ? view.bounds.height : -view.bounds.height
                previewView?.transform = CGAffineTransform(translationX: 0, y: baseY + translation.y)
            } else {
                let rubberBand = rubberBandClamp(translation.y, limit: view.bounds.height * 0.15)
                playerVC.view.transform = CGAffineTransform(translationX: 0, y: rubberBand)
            }
        }

        func handlePanEnded(translation: CGPoint, velocity: CGPoint) {
            let threshold = view.bounds.height * 0.25
            let shouldComplete = abs(translation.y) > threshold || abs(velocity.y) > 1000
            let hasTarget = targetChannelInfo(for: swipeDirection) != nil

            guard shouldComplete, hasTarget, swipeDirection != .none else {
                snapBack()
                return
            }

            let finalY: CGFloat = swipeDirection == .upward ? -view.bounds.height : view.bounds.height
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.95, initialSpringVelocity: 0, options: .curveEaseOut) {
                self.playerVC.view.transform = CGAffineTransform(translationX: 0, y: finalY)
                self.previewView?.transform = .identity
            } completion: { _ in
                if self.swipeDirection == .upward {
                    self.onNext?()
                } else {
                    self.onPrevious?()
                }
                self.playerVC.view.transform = .identity
                self.previewView?.removeFromSuperview()
                self.previewView = nil
                self.swipeDirection = .none
                self.playerVC.flashControls()
                self.channelBar.isHidden = (self.playerViewModel?.channelList.count ?? 0) <= 1
            }
        }

        func targetChannelInfo(for direction: SwipeDirection) -> (name: String, group: String)? {
            switch direction {
            case .upward:
                nextChannelInfo?()
            case .downward:
                previousChannelInfo?()
            case .none:
                nil
            }
        }

        func snapBack() {
            let baseY: CGFloat = swipeDirection == .upward ? view.bounds.height : -view.bounds.height
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) {
                self.playerVC.view.transform = .identity
                self.previewView?.transform = CGAffineTransform(translationX: 0, y: baseY)
            } completion: { _ in
                self.previewView?.removeFromSuperview()
                self.previewView = nil
                self.swipeDirection = .none
                self.playerVC.showsPlaybackControls = true
                self.channelBar.isHidden = (self.playerViewModel?.channelList.count ?? 0) <= 1
            }
        }

        func rubberBandClamp(_ offset: CGFloat, limit: CGFloat) -> CGFloat {
            let sign: CGFloat = offset < 0 ? -1 : 1
            let absOffset = abs(offset)
            return sign * limit * (1 - exp(-absOffset / limit))
        }

        func makePreviewView(name: String, group: String) -> UIView {
            let container = UIView()
            container.backgroundColor = .black

            let nameLabel = UILabel()
            nameLabel.text = name
            nameLabel.font = .systemFont(ofSize: 24, weight: .semibold)
            nameLabel.textColor = .white
            nameLabel.textAlignment = .center
            nameLabel.translatesAutoresizingMaskIntoConstraints = false

            let groupLabel = UILabel()
            groupLabel.text = group
            groupLabel.font = .systemFont(ofSize: 15, weight: .regular)
            groupLabel.textColor = .secondaryLabel
            groupLabel.textAlignment = .center
            groupLabel.translatesAutoresizingMaskIntoConstraints = false

            let stack = UIStackView(arrangedSubviews: [nameLabel, groupLabel])
            stack.axis = .vertical
            stack.spacing = 6
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(stack)

            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 32),
            ])

            return container
        }
    }

    extension ChannelSwipeContainerVC: UIGestureRecognizerDelegate {
        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool {
            true
        }
    }
#endif
