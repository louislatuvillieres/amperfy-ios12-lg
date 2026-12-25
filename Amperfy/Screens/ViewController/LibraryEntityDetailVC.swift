import Foundation
import UIKit
import AmperfyKit

typealias GetPlayContextCallback = () -> PlayContext?
typealias GetPlayerIndexCallback = () -> PlayerIndex?

/// Apple Music style "…" menu: a card sliding up from the bottom with a small header and grouped action rows.
class LibraryEntityDetailVC: UIViewController {
    
    private struct Action {
        let title: String
        let image: UIImage
        var isDestructive = false
        let handler: () -> Void
    }
    
    private enum Item {
        case action(Action)
        case rating
    }
    
    private static let sideMargin: CGFloat = 8
    private static let cornerRadius: CGFloat = 13
    private static let headerHeight: CGFloat = 76
    private static let rowHeight: CGFloat = 56
    private static let groupGap: CGFloat = 8
    private static let cancelHeight: CGFloat = 56
    private static let groupGapColor = UIColor(white: 0.94, alpha: 1)
    private static let separatorColor = UIColor(white: 0.85, alpha: 1)
    
    private var rootView: UIViewController?
    private var playContextCb: GetPlayContextCallback?
    private var playerIndexCb: GetPlayerIndexCallback?
    private var appDelegate: AppDelegate!
    private var entityContainer: PlayableContainable!
    
    private let dimView = UIView()
    private let sheetView = UIView()
    private let menuCard = UIView()
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let cancelButton = MenuRowButton()
    private let artworkView = EntityImageView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var ratingView: RatingView?
    private var rowViews = [UIView]()
    private var actionsByTag = [Int: () -> Void]()

    private var entityPlayables: [AbstractPlayable] {
        return entityContainer?.playables.filterCached(dependigOn: appDelegate.persistentStorage.settings.isOfflineMode) ?? [AbstractPlayable]()
    }
    private var isOffline: Bool { return appDelegate.persistentStorage.settings.isOfflineMode }
    
    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(container: PlayableContainable, on rootView: UIViewController, playContextCb: GetPlayContextCallback? = nil, playerIndexCb: GetPlayerIndexCallback? = nil) {
        self.entityContainer = container
        self.rootView = rootView
        self.playContextCb = playContextCb
        self.playerIndexCb = playerIndexCb
    }
    
    // MARK: - View
    
    override func viewDidLoad() {
        super.viewDidLoad()
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        view.backgroundColor = .clear
        
        dimView.backgroundColor = UIColor(white: 0, alpha: 0.4)
        dimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pressedCancel)))
        view.addSubview(dimView)
        view.addSubview(sheetView)
        
        menuCard.backgroundColor = .backgroundColor
        menuCard.layer.cornerRadius = Self.cornerRadius
        menuCard.clipsToBounds = true
        sheetView.addSubview(menuCard)
        menuCard.addSubview(scrollView)
        scrollView.addSubview(contentView)
        
        titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .labelColor
        subtitleLabel.font = UIFont.systemFont(ofSize: 14)
        subtitleLabel.textColor = .secondaryLabelColor
        [artworkView, titleLabel, subtitleLabel].forEach { contentView.addSubview($0) }
        
        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.titleLabel?.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        cancelButton.setTitleColor(.appAccent, for: .normal)
        cancelButton.backgroundColor = .backgroundColor
        cancelButton.layer.cornerRadius = Self.cornerRadius
        cancelButton.clipsToBounds = true
        cancelButton.addTarget(self, action: #selector(pressedCancel), for: .touchUpInside)
        sheetView.addSubview(cancelButton)
        
        refresh()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        view.layoutIfNeeded()
        if let coordinator = transitionCoordinator {
            sheetView.transform = hiddenTransform
            coordinator.animate(alongsideTransition: { _ in
                self.sheetView.transform = .identity
            }, completion: { _ in
                self.sheetView.transform = .identity
            })
        }
        
        guard appDelegate.persistentStorage.settings.isOnlineMode, let container = entityContainer else { return }
        container.fetchAsync(storage: appDelegate.persistentStorage, backendApi: appDelegate.backendApi, playableDownloadManager: appDelegate.playableDownloadManager) {
            self.refresh()
        }
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        transitionCoordinator?.animate(alongsideTransition: { _ in
            self.sheetView.transform = self.hiddenTransform
        }, completion: nil)
    }
    
    private var hiddenTransform: CGAffineTransform {
        return CGAffineTransform(translationX: 0, y: sheetView.bounds.height + 20)
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Frames are only defined with an identity transform
        let transform = sheetView.transform
        sheetView.transform = .identity
        defer { sheetView.transform = transform }
        
        dimView.frame = view.bounds
        var safeTop = UIApplication.shared.statusBarFrame.height
        var safeBottom: CGFloat = 0
        if #available(iOS 11.0, *) {
            safeTop = max(safeTop, view.safeAreaInsets.top)
            safeBottom = view.safeAreaInsets.bottom
        }
        let width = view.bounds.width - 2 * Self.sideMargin
        
        // Header
        artworkView.frame = CGRect(x: 14, y: 10, width: 56, height: 56)
        let labelX = artworkView.frame.maxX + 12
        let labelWidth = width - labelX - 14
        if subtitleLabel.text?.isEmpty ?? true {
            titleLabel.frame = CGRect(x: labelX, y: 10, width: labelWidth, height: 56)
            subtitleLabel.frame = .zero
        } else {
            titleLabel.frame = CGRect(x: labelX, y: 17, width: labelWidth, height: 20)
            subtitleLabel.frame = CGRect(x: labelX, y: 39, width: labelWidth, height: 18)
        }
        
        // Rows
        var y = Self.headerHeight
        for row in rowViews {
            row.frame = CGRect(x: 0, y: y, width: width, height: row.frame.height)
            y += row.frame.height
        }
        let contentHeight = y
        contentView.frame = CGRect(x: 0, y: 0, width: width, height: contentHeight)
        scrollView.contentSize = contentView.frame.size
        
        // Sheet pinned to the bottom, scrolling when it does not fit
        let maxMenuHeight = view.bounds.height - safeTop - 20 - Self.cancelHeight - Self.groupGap - Self.sideMargin - safeBottom
        let menuHeight = min(contentHeight, maxMenuHeight)
        scrollView.isScrollEnabled = contentHeight > maxMenuHeight
        let sheetHeight = menuHeight + Self.groupGap + Self.cancelHeight
        sheetView.frame = CGRect(x: Self.sideMargin, y: view.bounds.height - safeBottom - Self.sideMargin - sheetHeight, width: width, height: sheetHeight)
        menuCard.frame = CGRect(x: 0, y: 0, width: width, height: menuHeight)
        scrollView.frame = menuCard.bounds
        cancelButton.frame = CGRect(x: 0, y: menuHeight + Self.groupGap, width: width, height: Self.cancelHeight)
    }
    
    // MARK: - Content
    
    func refresh() {
        guard isViewLoaded, let container = entityContainer else { return }
        artworkView.display(container: container)
        titleLabel.text = container.name
        let info = container.info(for: appDelegate.backendProxy.selectedApi, type: .short)
        subtitleLabel.text = container.subtitle ?? (info.isEmpty ? nil : info)
        
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()
        actionsByTag.removeAll()
        for group in buildGroups() where !group.isEmpty {
            addRowView(Self.gapView())
            for (index, item) in group.enumerated() {
                addItem(item)
                if index < group.count - 1 {
                    addRowView(Self.separatorView())
                }
            }
        }
        view.setNeedsLayout()
    }
    
    private func buildGroups() -> [[Item]] {
        let container = entityContainer!
        let song = (container as? AbstractPlayable)?.asSong
        let album = container as? Album
        let isMusic = container.playContextType == .music
        let playables = container.playables
        
        var playGroup = [Item]()
        var queueGroup = [Item]()
        let playNext = Item.action(Action(title: "Play Next", image: .userQueueInsert, handler: { [unowned self] in self.insertUserQueue() }))
        let playLater = Item.action(Action(title: "Play Later", image: .userQueueAppend, handler: { [unowned self] in self.appendUserQueue() }))
        if let song = song {
            // Queue rows already live in the queue, the player's song is playing
            if playContextCb != nil, playerIndexCb == nil, song.isCached || !isOffline {
                queueGroup = [playNext, playLater]
            }
        } else if isMusic, playables.hasCachedItems || !isOffline {
            playGroup.append(.action(Action(title: "Play", image: .play, handler: { [unowned self] in self.play() })))
            playGroup.append(.action(Action(title: "Shuffle", image: .shuffle, handler: { [unowned self] in self.playShuffled() })))
            queueGroup = [playNext, playLater]
        }
        
        var libraryGroup = [Item]()
        let queuedPlayables = playables.filter { !$0.isCached && DetailActionsView.isQueued($0) }
        if playables.contains(where: { !$0.isCached && !DetailActionsView.isQueued($0) }), !isOffline, container.isDownloadAvailable {
            libraryGroup.append(.action(Action(title: "Download", image: .download, handler: { [unowned self] in self.download() })))
        }
        if !queuedPlayables.isEmpty {
            libraryGroup.append(.action(Action(title: "Cancel Download", image: DetailActionsView.stopImage, isDestructive: true, handler: { [unowned self] in
                self.appDelegate.playableDownloadManager.cancelDownloads(for: queuedPlayables)
                self.dismiss(animated: true)
            })))
        }
        if playables.hasCachedItems {
            libraryGroup.append(.action(Action(title: "Remove Download", image: .trash, isDestructive: true, handler: { [unowned self] in self.deleteCache() })))
        }
        if !isOffline, isMusic {
            libraryGroup.append(.action(Action(title: "Add to a Playlist…", image: .playlist, handler: { [unowned self] in self.addToPlaylist() })))
        }
        if let playlist = container as? Playlist, !isOffline, !playlist.isSmartPlaylist {
            libraryGroup.append(.action(Action(title: "Delete Playlist", image: .trash, isDestructive: true, handler: { [unowned self] in self.deletePlaylist(playlist) })))
        }
        
        var navigationGroup = [Item]()
        if song?.album != nil {
            navigationGroup.append(.action(Action(title: "Go to Album", image: .album, handler: { [unowned self] in self.showAlbum() })))
        }
        if song?.artist != nil || album?.artist != nil {
            navigationGroup.append(.action(Action(title: "Go to Artist", image: .artist, handler: { [unowned self] in self.showArtist() })))
        }
        
        let ratingGroup: [Item] = (container is AbstractLibraryEntity && container.isRateable) ? [.rating] : []
        
        // Opened from the player (current song or a queue row): queue management
        var playerGroup = [Item]()
        if playContextCb == nil, song != nil {
            if !appDelegate.player.userQueue.isEmpty {
                playerGroup.append(.action(Action(title: "Clear Playing Next", image: .userQueueInsert, handler: { [unowned self] in self.clearUserQueue() })))
            }
            if !isOffline {
                playerGroup.append(.action(Action(title: "Add Queue to a Playlist…", image: .playlist, handler: { [unowned self] in self.addContextQueueToPlaylist() })))
            }
            playerGroup.append(.action(Action(title: "Clear Player", image: .trash, isDestructive: true, handler: { [unowned self] in self.clearPlayer() })))
        }
        
        return [playGroup, queueGroup, libraryGroup, navigationGroup, ratingGroup, playerGroup]
    }
    
    private func addRowView(_ row: UIView) {
        rowViews.append(row)
        contentView.addSubview(row)
    }
    
    private func addItem(_ item: Item) {
        switch item {
        case .action(let action):
            let tag = actionsByTag.count + 1
            actionsByTag[tag] = action.handler
            addRowView(makeRow(action: action, tag: tag))
        case .rating:
            addRowView(makeRatingRow())
        }
    }
    
    // Rows are built 100pt wide and stretched by autoresizing in viewDidLayoutSubviews
    private func makeRow(action: Action, tag: Int) -> UIView {
        let button = MenuRowButton(frame: CGRect(x: 0, y: 0, width: 100, height: Self.rowHeight))
        button.backgroundColor = .backgroundColor
        button.tag = tag
        button.accessibilityLabel = action.title
        button.addTarget(self, action: #selector(pressedRow(_:)), for: .touchUpInside)
        
        let label = UILabel(frame: CGRect(x: 16, y: 0, width: 100 - 16 - 50, height: Self.rowHeight))
        label.text = action.title
        label.font = UIFont.systemFont(ofSize: 17)
        label.textColor = action.isDestructive ? .systemRed : .labelColor
        label.autoresizingMask = [.flexibleWidth]
        button.addSubview(label)
        
        let icon = UIImageView(frame: CGRect(x: 100 - 16 - 22, y: (Self.rowHeight - 22) / 2, width: 22, height: 22))
        icon.image = action.image.withRenderingMode(.alwaysTemplate)
        icon.tintColor = action.isDestructive ? .systemRed : .appAccent
        icon.contentMode = .scaleAspectFit
        icon.autoresizingMask = [.flexibleLeftMargin]
        button.addSubview(icon)
        return button
    }
    
    private func makeRatingRow() -> UIView {
        let row = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: Self.rowHeight))
        row.backgroundColor = .backgroundColor
        if ratingView == nil {
            ratingView = ViewBuilder<RatingView>.createFromNib(withinFixedFrame: CGRect(x: 0, y: 0, width: 300, height: RatingView.frameHeight))
        }
        if let ratingView = ratingView, let entity = entityContainer as? AbstractLibraryEntity {
            ratingView.frame = CGRect(x: 10, y: (Self.rowHeight - RatingView.frameHeight) / 2, width: 300, height: RatingView.frameHeight)
            ratingView.autoresizingMask = [.flexibleWidth]
            row.addSubview(ratingView)
            ratingView.display(entity: entity)
        }
        return row
    }
    
    private static func gapView() -> UIView {
        let gap = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: groupGap))
        gap.backgroundColor = groupGapColor
        return gap
    }
    
    private static func separatorView() -> UIView {
        let separator = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 1 / UIScreen.main.scale))
        separator.backgroundColor = separatorColor
        return separator
    }
    
    // MARK: - Actions
    
    @objc private func pressedRow(_ sender: UIButton) {
        actionsByTag[sender.tag]?()
    }
    
    @objc private func pressedCancel() {
        dismiss(animated: true)
    }
    
    private func play() {
        dismiss(animated: true)
        guard !entityPlayables.isEmpty else { return }
        if let context = playContextCb?() {
            appDelegate.player.play(context: context)
        } else {
            appDelegate.player.play(context: PlayContext(containable: entityContainer, playables: entityPlayables))
        }
    }
    
    private func playShuffled() {
        dismiss(animated: true)
        guard !entityPlayables.isEmpty else { return }
        if let context = playContextCb?() {
            appDelegate.player.playShuffled(context: context)
        } else {
            appDelegate.player.playShuffled(context: PlayContext(containable: entityContainer, playables: entityPlayables))
        }
    }
    
    private func insertUserQueue() {
        dismiss(animated: true)
        guard !entityPlayables.isEmpty else { return }
        appDelegate.player.insertUserQueue(playables: entityPlayables)
    }
    
    private func appendUserQueue() {
        dismiss(animated: true)
        guard !entityPlayables.isEmpty else { return }
        appDelegate.player.appendUserQueue(playables: entityPlayables)
    }
    
    private func addToPlaylist() {
        let playables = entityPlayables
        let rootView = self.rootView
        dismiss(animated: true) {
            guard !playables.isEmpty else { return }
            let selectPlaylistVC = PlaylistSelectorVC.instantiateFromAppStoryboard()
            selectPlaylistVC.itemsToAdd = playables
            rootView?.present(UINavigationController(rootViewController: selectPlaylistVC), animated: true)
        }
    }
    
    private func download() {
        let playables = entityPlayables.filter { !$0.isCached }
        let rootView = self.rootView
        let downloadManager = appDelegate.playableDownloadManager
        dismiss(animated: true) {
            guard !playables.isEmpty else { return }
            DetailActionsView.confirmDownload(count: playables.count, on: rootView) {
                downloadManager.download(objects: playables)
            }
        }
    }
    
    private func deleteCache() {
        dismiss(animated: true)
        guard entityPlayables.hasCachedItems else { return }
        appDelegate.playableDownloadManager.removeFinishedDownload(for: entityPlayables)
        appDelegate.library.deleteCache(of: entityPlayables)
        appDelegate.library.saveContext()
        if let rootTableView = rootView as? UITableViewController {
            rootTableView.tableView.reloadData()
        }
    }
    
    private func deletePlaylist(_ playlist: Playlist) {
        let rootView = self.rootView
        dismiss(animated: true) {
            let alert = UIAlertController(title: "Delete \"\(playlist.name)\"?", message: "The playlist is also deleted on the server.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                let appDelegate = self.appDelegate!
                appDelegate.uploadPlaylistChange { (context, syncer) in
                    let syncLibrary = LibraryStorage(context: context)
                    let playlistAsync = playlist.getManagedObject(in: context, library: syncLibrary)
                    syncer.syncUpload(playlistToDelete: playlistAsync)
                    // Delete locally only once the upload has read the playlist: a deleted object can't be faulted in
                    DispatchQueue.main.async {
                        appDelegate.library.deletePlaylist(playlist)
                        appDelegate.library.saveContext()
                        // The detail of a deleted playlist has nothing left to show
                        if rootView is PlaylistDetailVC {
                            rootView?.navigationController?.popViewController(animated: true)
                        }
                    }
                }
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            rootView?.present(alert, animated: true)
        }
    }
    
    private func showArtist() {
        let album = entityContainer as? Album
        guard let artist = (entityContainer as? AbstractPlayable)?.asSong?.artist ?? album?.artist else { return }
        let rootView = self.rootView
        dismiss(animated: true) {
            let artistDetailVC = ArtistDetailVC.instantiateFromAppStoryboard()
            artistDetailVC.artist = artist
            artistDetailVC.albumToScrollTo = album
            Self.show(artistDetailVC, from: rootView)
        }
    }
    
    private func showAlbum() {
        let song = (entityContainer as? AbstractPlayable)?.asSong
        guard let album = song?.album else { return }
        let rootView = self.rootView
        dismiss(animated: true) {
            let albumDetailVC = AlbumDetailVC.instantiateFromAppStoryboard()
            albumDetailVC.album = album
            albumDetailVC.songToScrollTo = song
            Self.show(albumDetailVC, from: rootView)
        }
    }
    
    private static func show(_ vc: UIViewController, from rootView: UIViewController?) {
        if let popupPlayer = rootView as? PopupPlayerVC {
            popupPlayer.closePopupPlayerAndDisplayInLibraryTab(vc: vc)
        } else if let navController = rootView?.navigationController {
            navController.pushViewController(vc, animated: true)
        }
    }
    
    private func clearPlayer() {
        dismiss(animated: true)
        appDelegate.player.clearQueues()
        if let popupPlayer = rootView as? PopupPlayerVC {
            popupPlayer.reloadData()
            popupPlayer.playerView?.refreshPlayer()
        }
    }
    
    private func clearUserQueue() {
        dismiss(animated: true)
        if let popupPlayer = rootView as? PopupPlayerVC {
            popupPlayer.clearUserQueue()
        }
    }
    
    private func addContextQueueToPlaylist() {
        dismiss(animated: true)
        let selectPlaylistVC = PlaylistSelectorVC.instantiateFromAppStoryboard()
        var itemsToAdd = appDelegate.player.prevQueue.filterSongs()
        if let currentlyPlaying = appDelegate.player.currentlyPlaying, currentlyPlaying.isSong {
            itemsToAdd.append(currentlyPlaying)
        }
        itemsToAdd.append(contentsOf: appDelegate.player.nextQueue.filterSongs())
        selectPlaylistVC.itemsToAdd = itemsToAdd
        rootView?.present(UINavigationController(rootViewController: selectPlaylistVC), animated: true)
    }
}

/// Row button with the grey pressed state of iOS action sheets.
private class MenuRowButton: UIButton {
    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? UIColor(white: 0.9, alpha: 1) : .backgroundColor
        }
    }
}

extension UIViewController {
    /// Opens the Apple Music style "…" menu for an album, playlist, artist or genre
    func showEntityMenu(for container: PlayableContainable) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let detailVC = LibraryEntityDetailVC()
        detailVC.display(container: container, on: self)
        present(detailVC, animated: true)
    }
}
