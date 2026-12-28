#if os(tvOS)
    import HTVCore
    import UIKit

    final class TVChannelGuideViewController: UIViewController {
        private static let panelSize = CGSize(width: 1120, height: 720)
        private static let contentInsets = NSDirectionalEdgeInsets(top: 48, leading: 56, bottom: 48, trailing: 56)
        private static let rowHeight: CGFloat = 96

        private weak var playerViewModel: PlayerViewModel?
        private var channels: [Channel] = []
        private var channelIndexByID: [UUID: Int] = [:]
        private var channelListRevision: Int?
        private var currentChannelID: UUID?
        private let panelView = UIView()
        private let collectionView: UICollectionView = {
            let layout = UICollectionViewFlowLayout()
            layout.minimumLineSpacing = 4
            layout.sectionInset = .zero
            layout.estimatedItemSize = .zero
            return UICollectionView(frame: .zero, collectionViewLayout: layout)
        }()

        private var lastCollectionSize: CGSize = .zero
        private var needsScrollToCurrentChannel = false

        override var preferredContentSize: CGSize {
            get { Self.panelSize }
            set {}
        }

        override var preferredFocusEnvironments: [UIFocusEnvironment] {
            if let indexPath = currentIndexPath,
               let cell = collectionView.cellForItem(at: indexPath)
            {
                return [cell]
            }
            return [collectionView]
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            title = appLocalized("Channels")
            view.backgroundColor = .clear
            view.clipsToBounds = false

            panelView.translatesAutoresizingMaskIntoConstraints = false
            panelView.backgroundColor = .clear
            view.addSubview(panelView)

            let titleLabel = UILabel()
            titleLabel.text = appLocalized("Channels")
            titleLabel.font = .systemFont(ofSize: 38, weight: .semibold)
            titleLabel.textColor = .white
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            panelView.addSubview(titleLabel)

            collectionView.translatesAutoresizingMaskIntoConstraints = false
            collectionView.backgroundColor = .clear
            collectionView.contentInsetAdjustmentBehavior = .never
            collectionView.remembersLastFocusedIndexPath = true
            collectionView.dataSource = self
            collectionView.delegate = self
            collectionView.register(TVChannelGuideCell.self, forCellWithReuseIdentifier: TVChannelGuideCell.reuseID)
            panelView.addSubview(collectionView)

            NSLayoutConstraint.activate([
                panelView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                panelView.topAnchor.constraint(equalTo: view.topAnchor),
                panelView.widthAnchor.constraint(equalToConstant: Self.panelSize.width),
                panelView.heightAnchor.constraint(equalToConstant: Self.panelSize.height),

                titleLabel.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: Self.contentInsets.leading),
                titleLabel.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -Self.contentInsets.trailing),
                titleLabel.topAnchor.constraint(equalTo: panelView.topAnchor, constant: Self.contentInsets.top),

                collectionView.leadingAnchor.constraint(equalTo: panelView.leadingAnchor, constant: Self.contentInsets.leading),
                collectionView.trailingAnchor.constraint(equalTo: panelView.trailingAnchor, constant: -Self.contentInsets.trailing),
                collectionView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 28),
                collectionView.bottomAnchor.constraint(equalTo: panelView.bottomAnchor, constant: -Self.contentInsets.bottom),
            ])
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()

            if collectionView.bounds.size != lastCollectionSize {
                lastCollectionSize = collectionView.bounds.size
                collectionView.collectionViewLayout.invalidateLayout()
            }

            if needsScrollToCurrentChannel, collectionView.bounds.width > 0, collectionView.bounds.height > 0 {
                needsScrollToCurrentChannel = false
                scrollToCurrentChannel(animated: false)
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            needsScrollToCurrentChannel = true
            view.setNeedsLayout()
            view.layoutIfNeeded()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }

        func update(playerViewModel: PlayerViewModel) {
            self.playerViewModel = playerViewModel
            let newCurrentChannelID = playerViewModel.currentChannel?.id
            let shouldReload = playerViewModel.channelListRevision != channelListRevision
            let oldCurrentChannelID = currentChannelID

            if shouldReload {
                channels = playerViewModel.channelList
                channelIndexByID = Dictionary(
                    channels.enumerated().map { ($0.element.id, $0.offset) },
                    uniquingKeysWith: { first, _ in first }
                )
                channelListRevision = playerViewModel.channelListRevision
            }
            currentChannelID = newCurrentChannelID

            guard isViewLoaded else { return }

            if shouldReload {
                collectionView.reloadData()
                needsScrollToCurrentChannel = true
                view.setNeedsLayout()
                collectionView.collectionViewLayout.invalidateLayout()
            } else if oldCurrentChannelID != newCurrentChannelID {
                refreshCurrentIndicators(oldID: oldCurrentChannelID, newID: newCurrentChannelID)
            }
        }

        private var currentIndexPath: IndexPath? {
            guard let currentChannelID,
                  let index = channelIndexByID[currentChannelID] else { return nil }
            return IndexPath(item: index, section: 0)
        }

        private func scrollToCurrentChannel(animated: Bool) {
            guard let currentIndexPath,
                  currentIndexPath.item < collectionView.numberOfItems(inSection: 0),
                  collectionView.bounds.width > 0,
                  collectionView.bounds.height > 0
            else {
                needsScrollToCurrentChannel = true
                return
            }
            collectionView.scrollToItem(at: currentIndexPath, at: .centeredVertically, animated: animated)
        }

        private func refreshCurrentIndicators(oldID: UUID?, newID: UUID?) {
            let indexPaths = [oldID, newID].compactMap { id -> IndexPath? in
                guard let id,
                      let index = channelIndexByID[id] else { return nil }
                return IndexPath(item: index, section: 0)
            }

            for indexPath in indexPaths {
                guard let cell = collectionView.cellForItem(at: indexPath) as? TVChannelGuideCell else { continue }
                let channel = channels[indexPath.item]
                cell.configure(channel: channel, isCurrent: channel.id == currentChannelID)
            }
        }
    }

    extension TVChannelGuideViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        func collectionView(_: UICollectionView, numberOfItemsInSection _: Int) -> Int {
            channels.count
        }

        func collectionView(
            _ collectionView: UICollectionView,
            cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            guard let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TVChannelGuideCell.reuseID,
                for: indexPath
            ) as? TVChannelGuideCell else {
                return UICollectionViewCell()
            }
            let channel = channels[indexPath.item]
            cell.configure(channel: channel, isCurrent: channel.id == currentChannelID)
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            let channel = channels[indexPath.item]
            guard channel.id != currentChannelID else { return }
            let oldCurrentChannelID = currentChannelID
            currentChannelID = channel.id
            refreshCurrentIndicators(oldID: oldCurrentChannelID, newID: channel.id)
            collectionView.deselectItem(at: indexPath, animated: true)
            let playbackList = channels
            Task { @MainActor [weak self] in
                self?.playerViewModel?.play(channel, in: playbackList)
            }
        }

        func collectionView(
            _ collectionView: UICollectionView,
            layout _: UICollectionViewLayout,
            sizeForItemAt _: IndexPath
        ) -> CGSize {
            let fallbackWidth = Self.panelSize.width - Self.contentInsets.leading - Self.contentInsets.trailing
            let width = collectionView.bounds.width >= fallbackWidth * 0.75 ? collectionView.bounds.width : fallbackWidth
            return CGSize(width: width, height: Self.rowHeight)
        }

        func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
            currentIndexPath
        }
    }

    private final class TVChannelGuideCell: UICollectionViewCell {
        static let reuseID = "TVChannelGuideCell"

        private let iconView = UIImageView()
        private let nameLabel = UILabel()
        private let groupLabel = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)

            contentView.layer.cornerRadius = 0
            contentView.backgroundColor = .clear

            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.contentMode = .scaleAspectFit
            contentView.addSubview(iconView)

            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            nameLabel.font = .systemFont(ofSize: 28, weight: .semibold)
            nameLabel.textColor = .white
            nameLabel.numberOfLines = 1
            contentView.addSubview(nameLabel)

            groupLabel.translatesAutoresizingMaskIntoConstraints = false
            groupLabel.font = .systemFont(ofSize: 22, weight: .regular)
            groupLabel.textColor = .secondaryLabel
            groupLabel.numberOfLines = 1
            contentView.addSubview(groupLabel)

            NSLayoutConstraint.activate([
                iconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
                iconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 32),
                iconView.heightAnchor.constraint(equalToConstant: 32),

                nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 24),
                nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
                nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),

                groupLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
                groupLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
                groupLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
                groupLabel.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -14),
            ])
        }

        @available(*, unavailable) required init?(coder _: NSCoder) {
            fatalError()
        }

        override func prepareForReuse() {
            super.prepareForReuse()
            iconView.image = nil
            nameLabel.text = nil
            groupLabel.text = nil
            updateAppearance()
        }

        func configure(channel: Channel, isCurrent: Bool) {
            iconView.image = UIImage(systemName: isCurrent ? "play.fill" : "circle")
            iconView.tintColor = isCurrent ? .systemGreen : .clear
            nameLabel.text = channel.name
            groupLabel.text = channel.normalizedGroupTitle
            updateAppearance()
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            coordinator.addCoordinatedAnimations {
                self.updateAppearance()
            }
        }

        private func updateAppearance() {
            contentView.backgroundColor = isFocused ? .white : .clear
            nameLabel.textColor = isFocused ? .black : .white
            groupLabel.textColor = isFocused ? .darkGray : .secondaryLabel
        }
    }
#endif
