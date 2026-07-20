import AVKit
import SwiftUI
import HTVCore

#if os(tvOS)
public struct TVPlayerPresenter: UIViewControllerRepresentable {
    @Bindable var playerViewModel: PlayerViewModel

    public func makeUIViewController(context: Context) -> AutoShowControlsPlayerVC {
        let vc = AutoShowControlsPlayerVC()
        vc.player = playerViewModel.avPlayerEngine?.player
        vc.showsPlaybackControls = true
        vc.setupErrorOverlay()
        vc.onTogglePlayback = { [weak vm = playerViewModel] in vm?.togglePlayback() }
        vc.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
        vc.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
        vc.updateChannelGuide(playerViewModel: playerViewModel)
        return vc
    }

    public func makeCoordinator() -> TVCoordinator { TVCoordinator() }

    public func updateUIViewController(_ vc: AutoShowControlsPlayerVC, context: Context) {
        vc.player = playerViewModel.avPlayerEngine?.player
        let coordinator = context.coordinator
        let currentID = playerViewModel.currentChannel?.id
        if let currentID, currentID != coordinator.lastChannelID, coordinator.lastChannelID != nil {
            vc.flashControls()
        }
        coordinator.lastChannelID = currentID
        vc.showError(playerViewModel.errorMessage)
        vc.updateChannelGuide(playerViewModel: playerViewModel)
    }

    public final class TVCoordinator {
        var lastChannelID: UUID?
    }
}

public final class AutoShowControlsPlayerVC: AVPlayerViewController {
    var onTogglePlayback: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    private var errorLabel: UILabel?
    private var errorPill: UIView?
    private var errorDismissTask: Task<Void, Never>?
    private var channelGuideVC: TVChannelGuideViewController?

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        showsPlaybackControls = true
    }

    func updateChannelGuide(playerViewModel: PlayerViewModel) {
        let guide = channelGuideVC ?? TVChannelGuideViewController()
        guide.update(playerViewModel: playerViewModel)
        if customOverlayViewController !== guide {
            customOverlayViewController = guide
        }
        channelGuideVC = guide
    }

    func flashControls() {
        showsPlaybackControls = true
    }

    func setupErrorOverlay() {
        guard errorPill == nil,
              let overlay = contentOverlayView else { return }

        let pill = UIView()
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.backgroundColor = UIColor(white: 0, alpha: 0.78)
        pill.layer.cornerRadius = 22
        pill.alpha = 0
        overlay.addSubview(pill)

        let icon = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
        icon.tintColor = .systemYellow
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setContentHuggingPriority(.required, for: .horizontal)
        pill.addSubview(icon)

        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .white
        label.numberOfLines = 3
        label.translatesAutoresizingMaskIntoConstraints = false
        pill.addSubview(label)

        NSLayoutConstraint.activate([
            pill.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            pill.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 28),
            pill.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 60),
            pill.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -60),

            icon.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 18),
            icon.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),

            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -18),
            label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -14),
        ])

        errorLabel = label
        errorPill = pill
    }

    func showError(_ message: String?) {
        setupErrorOverlay()
        errorDismissTask?.cancel()
        if let message {
            errorLabel?.text = message
            errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
            errorPill?.alpha = 1
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4) { [weak self] in
                self?.errorPill?.transform = .identity
            }
            errorDismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                UIView.animate(withDuration: 0.25) {
                    self?.errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
                    self?.errorPill?.alpha = 0
                }
            }
        } else {
            UIView.animate(withDuration: 0.2) { [weak self] in
                self?.errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
                self?.errorPill?.alpha = 0
            }
        }
    }

    deinit {
        errorDismissTask?.cancel()
    }
}

#endif

#if os(iOS)
public struct NativePlayerPresenter: UIViewControllerRepresentable {
    @Bindable var playerViewModel: PlayerViewModel

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIViewController(context: Context) -> PlayerPresentationHostVC {
        let host = PlayerPresentationHostVC()
        host.onReadyToPresent = { [weak coordinator = context.coordinator] host in
            coordinator?.presentIfNeeded(from: host)
        }
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    public func updateUIViewController(_ host: PlayerPresentationHostVC, context: Context) {
        let coordinator = context.coordinator
        coordinator.viewModel = playerViewModel
        coordinator.host = host

        guard let player = playerViewModel.avPlayerEngine?.player else { return }

        if playerViewModel.isPresentingPlayer {
            if let container = coordinator.containerVC, container.presentingViewController != nil {
                container.playerVC.player = player
                container.updateChannelGuide(playerViewModel: playerViewModel)
                coordinator.flashControlsIfChannelChanged(playerViewModel.currentChannel?.id)
                coordinator.showError(playerViewModel.errorMessage)
            } else {
                let container = coordinator.containerVC ?? {
                    let kbVC = KeyboardPlayerVC()
                    kbVC.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
                    kbVC.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
                    kbVC.onSeekToLive = { [weak vm = playerViewModel] in vm?.seekToLive() }
                    kbVC.allowsPictureInPicturePlayback = true
                    kbVC.canStartPictureInPictureAutomaticallyFromInline = true
                    kbVC.allowsVideoFrameAnalysis = false
                    kbVC.speeds = []
                    kbVC.showsPlaybackControls = true
                    kbVC.delegate = coordinator

                    let newContainer = ChannelSwipeContainerVC(playerVC: kbVC)
                    newContainer.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
                    newContainer.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
                    newContainer.nextChannelInfo = { [weak vm = playerViewModel] in
                        guard let ch = vm?.nextChannel else { return nil }
                        return (ch.name, ch.normalizedGroupTitle)
                    }
                    newContainer.previousChannelInfo = { [weak vm = playerViewModel] in
                        guard let ch = vm?.previousChannel else { return nil }
                        return (ch.name, ch.normalizedGroupTitle)
                    }
                    newContainer.onWillDismiss = { [weak coordinator] in
                        coordinator?.isDismissingPlayer = true
                    }
                    newContainer.onDismissed = { [weak vm = playerViewModel] in
                        vm?.stop()
                    }

                    coordinator.containerVC = newContainer
                    newContainer.updateChannelGuide(playerViewModel: playerViewModel)
                    return newContainer
                }()

                container.playerVC.player = player
                container.updateChannelGuide(playerViewModel: playerViewModel)
                coordinator.lastChannelID = playerViewModel.currentChannel?.id
                coordinator.presentIfNeeded(from: host)
            }
        } else if let container = coordinator.containerVC, container.presentingViewController != nil {
            coordinator.isDismissingPlayer = true
            container.dismiss(animated: true)
        } else if !playerViewModel.isPresentingPlayer {
            coordinator.isDismissingPlayer = false
        }

        coordinator.showError(playerViewModel.errorMessage)
    }

    @MainActor
    public final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        var containerVC: ChannelSwipeContainerVC?
        var playerVC: AVPlayerViewController? { containerVC?.playerVC }
        var viewModel: PlayerViewModel?
        var errorLabel: UILabel?
        var errorPill: UIView?
        var lastChannelID: UUID?
        var errorDismissTask: Task<Void, Never>?
        weak var host: PlayerPresentationHostVC?
        var isDismissingPlayer = false
        var isInPictureInPicture = false

        func setupErrorOverlay(on vc: AVPlayerViewController) {
            guard errorPill == nil,
                  let overlay = vc.contentOverlayView,
                  overlay.window != nil,
                  overlay.bounds.width > 0 else { return }

            let pill = UIView()
            pill.translatesAutoresizingMaskIntoConstraints = false
            pill.backgroundColor = UIColor(white: 0, alpha: 0.75)
            pill.layer.cornerRadius = 22
            pill.alpha = 0
            overlay.addSubview(pill)

            let icon = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
            icon.tintColor = .systemYellow
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.setContentHuggingPriority(.required, for: .horizontal)
            pill.addSubview(icon)

            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = .white
            label.numberOfLines = 2
            label.translatesAutoresizingMaskIntoConstraints = false
            pill.addSubview(label)

            NSLayoutConstraint.activate([
                pill.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                pill.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 16),
                pill.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.leadingAnchor, constant: 24),
                pill.trailingAnchor.constraint(lessThanOrEqualTo: overlay.trailingAnchor, constant: -24),

                icon.leadingAnchor.constraint(equalTo: pill.leadingAnchor, constant: 16),
                icon.centerYAnchor.constraint(equalTo: pill.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 20),
                icon.heightAnchor.constraint(equalToConstant: 20),

                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
                label.trailingAnchor.constraint(equalTo: pill.trailingAnchor, constant: -16),
                label.topAnchor.constraint(equalTo: pill.topAnchor, constant: 12),
                label.bottomAnchor.constraint(equalTo: pill.bottomAnchor, constant: -12),
            ])

            errorLabel = label
            errorPill = pill
        }

        func showError(_ message: String?) {
            errorDismissTask?.cancel()
            if errorPill == nil, let playerVC {
                setupErrorOverlay(on: playerVC)
            }
            if let message {
                errorLabel?.text = message
                errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
                errorPill?.alpha = 1
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.5) { [weak self] in
                    self?.errorPill?.transform = .identity
                }
                errorDismissTask = Task {
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled else { return }
                    UIView.animate(withDuration: 0.3) { [weak self] in
                        self?.errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
                        self?.errorPill?.alpha = 0
                    }
                }
            } else {
                UIView.animate(withDuration: 0.25) { [weak self] in
                    self?.errorPill?.transform = CGAffineTransform(translationX: 0, y: -100)
                    self?.errorPill?.alpha = 0
                }
            }
        }

        func flashControlsIfChannelChanged(_ channelID: UUID?) {
            guard let channelID, channelID != lastChannelID, lastChannelID != nil else {
                lastChannelID = channelID
                return
            }
            lastChannelID = channelID
            guard let vc = playerVC as? KeyboardPlayerVC else { return }
            vc.flashControls()
        }

        func presentIfNeeded(from host: PlayerPresentationHostVC? = nil) {
            guard let container = containerVC,
                  !isDismissingPlayer,
                  container.presentingViewController == nil,
                  viewModel?.isPresentingPlayer == true else { return }

            let host = host ?? self.host
            guard let host,
                  host.view.window != nil else { return }

            var top: UIViewController = host
            while let next = top.presentedViewController { top = next }
            top.present(container, animated: true) { [weak self, weak container] in
                guard let self,
                      let container else { return }
                self.setupErrorOverlay(on: container.playerVC)
                self.showError(self.viewModel?.errorMessage)
            }
        }

        public func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            isInPictureInPicture = true
            containerVC?.isInPictureInPicture = true
            isDismissingPlayer = false
        }

        public func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            isInPictureInPicture = false
            containerVC?.isInPictureInPicture = false
        }

        public func playerViewController(
            _ playerViewController: AVPlayerViewController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            guard let host,
                  let container = containerVC,
                  container.presentingViewController == nil,
                  viewModel?.isPresentingPlayer == true else {
                completionHandler(false)
                return
            }

            var top: UIViewController = host
            while let next = top.presentedViewController { top = next }
            top.present(container, animated: true) {
                completionHandler(true)
            }
        }

        func cleanup() {
            errorDismissTask?.cancel()
            containerVC?.playerVC.delegate = nil
            containerVC?.playerVC.player = nil
            containerVC = nil
            viewModel = nil
            host = nil
            isDismissingPlayer = false
            isInPictureInPicture = false
        }
    }

    public static func dismantleUIViewController(_ host: UIViewController, coordinator: Coordinator) {
        coordinator.cleanup()
    }
}

#endif
