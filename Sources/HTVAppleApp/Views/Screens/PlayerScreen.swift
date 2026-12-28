import AVKit
import HTVCore
import SwiftUI

#if os(tvOS)
    public struct TVPlayerPresenter: UIViewControllerRepresentable {
        @Bindable var playerViewModel: PlayerViewModel

        public func makeUIViewController(context _: Context) -> AutoShowControlsPlayerVC {
            let controller = AutoShowControlsPlayerVC()
            controller.player = playerViewModel.avPlayerEngine?.player
            controller.showsPlaybackControls = true
            controller.onRetry = { [weak vm = playerViewModel] in vm?.retryCurrentChannel() }
            controller.setupErrorOverlay()
            controller.updateChannelGuide(playerViewModel: playerViewModel)
            return controller
        }

        public func makeCoordinator() -> TVCoordinator {
            TVCoordinator()
        }

        public func updateUIViewController(_ controller: AutoShowControlsPlayerVC, context: Context) {
            controller.player = playerViewModel.avPlayerEngine?.player
            let coordinator = context.coordinator
            let currentID = playerViewModel.currentChannel?.id
            if let currentID, currentID != coordinator.lastChannelID, coordinator.lastChannelID != nil {
                controller.flashControls()
            }
            coordinator.lastChannelID = currentID
            controller.showError(playerViewModel.errorMessage, canRetry: playerViewModel.isRetryAvailable)
            controller.updateChannelGuide(playerViewModel: playerViewModel)
        }

        public final class TVCoordinator {
            var lastChannelID: UUID?
        }
    }

    public final class AutoShowControlsPlayerVC: AVPlayerViewController {
        var onRetry: (() -> Void)? {
            didSet { errorBanner.onRetry = onRetry }
        }

        private let errorBanner = PlayerErrorBanner(textStyle: .headline, displayDuration: .seconds(8))
        private var channelGuideVC: TVChannelGuideViewController?

        override public func viewDidAppear(_ animated: Bool) {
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
            guard let overlay = contentOverlayView else { return }
            errorBanner.install(in: overlay, topInset: 28, sideInset: 60)
        }

        func showError(_ message: String?, canRetry: Bool) {
            setupErrorOverlay()
            errorBanner.show(message, canRetry: canRetry)
        }
    }
#endif

#if os(iOS)
    public struct NativePlayerPresenter: UIViewControllerRepresentable {
        @Bindable var playerViewModel: PlayerViewModel

        public func makeCoordinator() -> Coordinator {
            Coordinator()
        }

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
            coordinator.errorBanner.onRetry = { [weak vm = playerViewModel] in vm?.retryCurrentChannel() }

            guard let player = playerViewModel.avPlayerEngine?.player else { return }

            if playerViewModel.isPresentingPlayer {
                if let container = coordinator.containerVC, container.presentingViewController != nil {
                    container.playerVC.player = player
                    container.updateChannelGuide(playerViewModel: playerViewModel)
                    coordinator.flashControlsIfChannelChanged(playerViewModel.currentChannel?.id)
                } else {
                    let container = coordinator.containerVC ?? coordinator.makeContainer(playerViewModel: playerViewModel)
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

            coordinator.showError(playerViewModel.errorMessage, canRetry: playerViewModel.isRetryAvailable)
        }

        @MainActor
        public final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
            var containerVC: ChannelSwipeContainerVC?
            var playerVC: AVPlayerViewController? {
                containerVC?.playerVC
            }

            var viewModel: PlayerViewModel?
            let errorBanner = PlayerErrorBanner(textStyle: .subheadline, displayDuration: .seconds(5))
            var lastChannelID: UUID?
            weak var host: PlayerPresentationHostVC?
            var isDismissingPlayer = false
            var isInPictureInPicture = false
            private var restoredFromPiP = false

            func makeContainer(playerViewModel: PlayerViewModel) -> ChannelSwipeContainerVC {
                let kbVC = KeyboardPlayerVC()
                kbVC.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
                kbVC.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
                kbVC.onSeekToLive = { [weak vm = playerViewModel] in vm?.seekToLive() }
                kbVC.allowsPictureInPicturePlayback = true
                kbVC.canStartPictureInPictureAutomaticallyFromInline = true
                kbVC.allowsVideoFrameAnalysis = false
                kbVC.speeds = []
                kbVC.showsPlaybackControls = true
                kbVC.delegate = self

                let newContainer = ChannelSwipeContainerVC(playerVC: kbVC)
                newContainer.onNext = { [weak vm = playerViewModel] in vm?.playNext() }
                newContainer.onPrevious = { [weak vm = playerViewModel] in vm?.playPrevious() }
                newContainer.nextChannelInfo = { [weak vm = playerViewModel] in
                    guard let channel = vm?.nextChannel else { return nil }
                    return (channel.name, channel.normalizedGroupTitle)
                }
                newContainer.previousChannelInfo = { [weak vm = playerViewModel] in
                    guard let channel = vm?.previousChannel else { return nil }
                    return (channel.name, channel.normalizedGroupTitle)
                }
                newContainer.onWillDismiss = { [weak self] in
                    self?.isDismissingPlayer = true
                }
                newContainer.onDismissed = { [weak vm = playerViewModel] in
                    vm?.stop()
                }

                containerVC = newContainer
                newContainer.updateChannelGuide(playerViewModel: playerViewModel)
                return newContainer
            }

            func setupErrorOverlay(on controller: AVPlayerViewController) {
                guard let overlay = controller.contentOverlayView, overlay.window != nil else { return }
                errorBanner.install(in: overlay, topInset: 16, sideInset: 24)
            }

            func showError(_ message: String?, canRetry: Bool) {
                if let playerVC {
                    setupErrorOverlay(on: playerVC)
                }
                errorBanner.show(message, canRetry: canRetry)
            }

            func flashControlsIfChannelChanged(_ channelID: UUID?) {
                guard let channelID, channelID != lastChannelID, lastChannelID != nil else {
                    lastChannelID = channelID
                    return
                }
                lastChannelID = channelID
                guard let controller = playerVC as? KeyboardPlayerVC else { return }
                controller.flashControls()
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
                while let next = top.presentedViewController {
                    top = next
                }
                top.present(container, animated: true) { [weak self, weak container] in
                    guard let self,
                          let container else { return }
                    setupErrorOverlay(on: container.playerVC)
                    showError(viewModel?.errorMessage, canRetry: viewModel?.isRetryAvailable ?? false)
                }
            }

            public func playerViewControllerWillStartPictureInPicture(_: AVPlayerViewController) {
                isInPictureInPicture = true
                restoredFromPiP = false
                containerVC?.isInPictureInPicture = true
                isDismissingPlayer = false
            }

            public func playerViewControllerDidStopPictureInPicture(_: AVPlayerViewController) {
                isInPictureInPicture = false
                containerVC?.isInPictureInPicture = false
                let isVisible = containerVC?.presentingViewController != nil
                if !restoredFromPiP, !isVisible {
                    viewModel?.handlePictureInPictureStopped(restoredUI: false)
                }
                restoredFromPiP = false
            }

            public func playerViewController(
                _: AVPlayerViewController,
                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
            ) {
                guard let host,
                      let container = containerVC,
                      container.presentingViewController == nil,
                      viewModel?.isPresentingPlayer == true
                else {
                    completionHandler(false)
                    return
                }

                restoredFromPiP = true
                var top: UIViewController = host
                while let next = top.presentedViewController {
                    top = next
                }
                top.present(container, animated: true) {
                    completionHandler(true)
                }
            }

            func cleanup() {
                errorBanner.show(nil)
                containerVC?.playerVC.delegate = nil
                containerVC?.playerVC.player = nil
                containerVC = nil
                viewModel = nil
                host = nil
                isDismissingPlayer = false
                isInPictureInPicture = false
                restoredFromPiP = false
            }
        }

        public static func dismantleUIViewController(_: UIViewController, coordinator: Coordinator) {
            coordinator.cleanup()
        }
    }
#endif
