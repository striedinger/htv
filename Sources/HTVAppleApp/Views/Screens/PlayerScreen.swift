import AVKit
import SwiftUI
import HTVCore

#if os(tvOS)
import GameController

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
    }

    public final class TVCoordinator {
        var lastChannelID: UUID?
    }
}

public final class AutoShowControlsPlayerVC: AVPlayerViewController {
    var onTogglePlayback: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    private var gesturesAdded = false
    private var errorLabel: UILabel?
    private var errorPill: UIView?
    private var errorDismissTask: Task<Void, Never>?
    private var remoteInput: TVRemoteInput?

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        showsPlaybackControls = true
        if remoteInput == nil {
            remoteInput = TVRemoteInput(
                onTogglePlayback: { [weak self] in
                    self?.onTogglePlayback?()
                    self?.flashControls()
                },
                onDebug: { [weak self] message in
                    self?.showError(message)
                }
            )
        }

        guard !gesturesAdded else { return }
        gesturesAdded = true

        let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        swipeUp.direction = .up
        swipeUp.cancelsTouchesInView = false
        view.addGestureRecognizer(swipeUp)

        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        swipeDown.direction = .down
        swipeDown.cancelsTouchesInView = false
        view.addGestureRecognizer(swipeDown)
    }

    @objc private func handleSwipe(_ gesture: UISwipeGestureRecognizer) {
        switch gesture.direction {
        case .up: onNext?()
        case .down: onPrevious?()
        default: break
        }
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

@MainActor
private final class TVRemoteInput {
    private let onTogglePlayback: () -> Void
    private let onDebug: (String) -> Void

    init(onTogglePlayback: @escaping () -> Void, onDebug: @escaping (String) -> Void) {
        self.onTogglePlayback = onTogglePlayback
        self.onDebug = onDebug
        configureControllers(GCController.controllers())
    }

    private func configureControllers(_ controllers: [GCController]) {
        for controller in controllers {
            configureController(controller)
        }
    }

    private func configureController(_ controller: GCController) {
        if let microGamepad = controller.microGamepad {
            microGamepad.reportsAbsoluteDpadValues = true
            microGamepad.buttonX.valueChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    self?.onDebug("Remote hardware: buttonX")
                    self?.onTogglePlayback()
                }
            }
        }

        if let extendedGamepad = controller.extendedGamepad {
            extendedGamepad.buttonX.valueChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor in
                    self?.onDebug("Remote hardware: extended buttonX")
                    self?.onTogglePlayback()
                }
            }
        }
    }
}
#endif

#if os(iOS)
public struct NativePlayerPresenter: UIViewControllerRepresentable {
    @Bindable var playerViewModel: PlayerViewModel

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        return host
    }

    public func updateUIViewController(_ host: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.viewModel = playerViewModel

        guard let player = playerViewModel.avPlayerEngine?.player else { return }

        if playerViewModel.isPresentingPlayer {
            if let container = coordinator.containerVC, container.presentingViewController != nil {
                container.playerVC.player = player
                coordinator.flashControlsIfChannelChanged(playerViewModel.currentChannel?.id)
                coordinator.showError(playerViewModel.errorMessage)
            } else {
                let container = coordinator.containerVC ?? {
                    let kbVC = KeyboardPlayerVC()
                    kbVC.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
                    kbVC.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
                    kbVC.onSeekToLive = { [weak vm = playerViewModel] in vm?.seekToLive() }
                    kbVC.allowsPictureInPicturePlayback = true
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
                    newContainer.onDismissed = { [weak vm = playerViewModel] in
                        vm?.stop()
                    }

                    coordinator.containerVC = newContainer
                    coordinator.setupErrorOverlay(on: kbVC)
                    return newContainer
                }()

                container.playerVC.player = player
                coordinator.lastChannelID = playerViewModel.currentChannel?.id

                DispatchQueue.main.async {
                    guard container.presentingViewController == nil,
                          let root = host.view.window?.rootViewController else { return }
                    var top = root
                    while let next = top.presentedViewController { top = next }
                    top.present(container, animated: true)
                }
            }
        } else if let container = coordinator.containerVC, container.presentingViewController != nil {
            container.dismiss(animated: true)
        }

        coordinator.showError(playerViewModel.errorMessage)
    }

    @MainActor
    public final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        var containerVC: ChannelSwipeContainerVC?
        var playerVC: AVPlayerViewController? { containerVC?.playerVC }
        var viewModel: PlayerViewModel?
        var errorLabel: UILabel?
        var errorPill: UIView?
        var lastChannelID: UUID?
        var errorDismissTask: Task<Void, Never>?

        func setupErrorOverlay(on vc: AVPlayerViewController) {
            guard let overlay = vc.contentOverlayView else { return }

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

        func cleanup() {
            errorDismissTask?.cancel()
            containerVC?.playerVC.delegate = nil
            containerVC?.playerVC.player = nil
            containerVC = nil
            viewModel = nil
        }
    }

    public static func dismantleUIViewController(_ host: UIViewController, coordinator: Coordinator) {
        coordinator.cleanup()
    }
}

#if os(iOS)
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
            UIKeyCommand(action: #selector(handlePrevious), input: UIKeyCommand.inputUpArrow, modifierFlags: [], discoverabilityTitle: "Previous Channel"),
            UIKeyCommand(action: #selector(handleNext), input: UIKeyCommand.inputDownArrow, modifierFlags: [], discoverabilityTitle: "Next Channel"),
            UIKeyCommand(action: #selector(handleLive), input: "l", modifierFlags: [], discoverabilityTitle: "Jump to Live"),
        ]
    }

    @objc private func handlePrevious() { onPrevious?(); flashControls() }
    @objc private func handleNext() { onNext?(); flashControls() }

    func flashControls() {
        showsPlaybackControls = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.showsPlaybackControls = true
        }
    }
    @objc private func handleLive() { onSeekToLive?() }
}

// MARK: - TikTok-style swipe container

final class ChannelSwipeContainerVC: UIViewController {
    let playerVC: KeyboardPlayerVC
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onDismissed: (() -> Void)?
    var nextChannelInfo: (() -> (name: String, group: String)?)?
    var previousChannelInfo: (() -> (name: String, group: String)?)?

    private var previewView: UIView?
    private var swipeDirection: SwipeDirection = .none

    private enum SwipeDirection { case none, up, down }

    init(playerVC: KeyboardPlayerVC) {
        self.playerVC = playerVC
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismissed?()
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
    }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(action: #selector(handleEscape), input: UIKeyCommand.inputEscape, modifierFlags: [], discoverabilityTitle: "Close Player"),
        ]
    }

    override var canBecomeFirstResponder: Bool { true }

    @objc private func handleEscape() {
        dismiss(animated: true)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: view)

        switch gesture.state {
        case .began:
            swipeDirection = .none
            playerVC.showsPlaybackControls = false

        case .changed:
            guard abs(translation.y) > abs(translation.x) else { return }

            let newDirection: SwipeDirection = translation.y < 0 ? .up : .down
            let targetInfo: (name: String, group: String)?
            if newDirection == .up {
                targetInfo = nextChannelInfo?()
            } else {
                targetInfo = previousChannelInfo?()
            }

            if newDirection != swipeDirection {
                previewView?.removeFromSuperview()
                previewView = nil
                swipeDirection = newDirection
            }

            if previewView == nil, let info = targetInfo {
                let preview = makePreviewView(name: info.name, group: info.group)
                preview.frame = view.bounds
                let startY: CGFloat = newDirection == .up ? view.bounds.height : -view.bounds.height
                preview.transform = CGAffineTransform(translationX: 0, y: startY)
                view.insertSubview(preview, belowSubview: playerVC.view)
                previewView = preview
            }

            if targetInfo != nil {
                playerVC.view.transform = CGAffineTransform(translationX: 0, y: translation.y)
                let baseY: CGFloat = swipeDirection == .up ? view.bounds.height : -view.bounds.height
                previewView?.transform = CGAffineTransform(translationX: 0, y: baseY + translation.y)
            } else {
                // Rubber-band when no next/previous channel
                let rubberBand = rubberBandClamp(translation.y, limit: view.bounds.height * 0.15)
                playerVC.view.transform = CGAffineTransform(translationX: 0, y: rubberBand)
            }

        case .ended, .cancelled:
            let velocity = gesture.velocity(in: view)
            let threshold = view.bounds.height * 0.25
            let shouldComplete = abs(translation.y) > threshold || abs(velocity.y) > 1000

            let hasTarget = swipeDirection == .up ? nextChannelInfo?() != nil : previousChannelInfo?() != nil

            if shouldComplete && hasTarget && swipeDirection != .none {
                let finalY: CGFloat = swipeDirection == .up ? -view.bounds.height : view.bounds.height
                UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.95, initialSpringVelocity: 0, options: .curveEaseOut) {
                    self.playerVC.view.transform = CGAffineTransform(translationX: 0, y: finalY)
                    self.previewView?.transform = .identity
                } completion: { _ in
                    if self.swipeDirection == .up {
                        self.onNext?()
                    } else {
                        self.onPrevious?()
                    }
                    self.playerVC.view.transform = .identity
                    self.previewView?.removeFromSuperview()
                    self.previewView = nil
                    self.swipeDirection = .none
                    self.playerVC.flashControls()
                }
            } else {
                snapBack()
            }

        default:
            break
        }
    }

    private func snapBack() {
        let baseY: CGFloat = swipeDirection == .up ? view.bounds.height : -view.bounds.height
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) {
            self.playerVC.view.transform = .identity
            self.previewView?.transform = CGAffineTransform(translationX: 0, y: baseY)
        } completion: { _ in
            self.previewView?.removeFromSuperview()
            self.previewView = nil
            self.swipeDirection = .none
            self.playerVC.showsPlaybackControls = true
        }
    }

    private func rubberBandClamp(_ offset: CGFloat, limit: CGFloat) -> CGFloat {
        let sign: CGFloat = offset < 0 ? -1 : 1
        let absOffset = abs(offset)
        return sign * limit * (1 - exp(-absOffset / limit))
    }

    private func makePreviewView(name: String, group: String) -> UIView {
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
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif
#endif
