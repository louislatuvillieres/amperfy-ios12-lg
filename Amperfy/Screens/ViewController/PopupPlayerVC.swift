import UIKit
import AmperfyKit

class PopupPlayerVC: UIViewController, UITableViewDelegate, UITableViewDataSource, UIScrollViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate {

    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var playerPlaceholderView: UIView!
    
    private var playerViewToTableViewConstraint: NSLayoutConstraint?
    
    var appDelegate: AppDelegate!
    var player: PlayerFacade!
    var playerView: PlayerView?
    var hostingTabBarVC: TabBarVC?
    // Arpeggi-style background: the current cover, blurred to near white
    private let backgroundArtworkView = UIImageView()
    private let backgroundBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .extraLight))
    private let sectionViews = PlayerQueueType.allCases.map { _ in QueueSectionHeader() }
    var nextViewSizeDueToDeviceRotation: CGSize?

    override func viewDidLoad() {
        super.viewDidLoad()
        self.tableView.delegate = self
        self.tableView.dataSource = self
        self.tableView.dragDelegate = self
        self.tableView.dropDelegate = self
        self.tableView.dragInteractionEnabled = true
            
        appDelegate = (UIApplication.shared.delegate as! AppDelegate)
        player = appDelegate.player
        player.addNotifier(notifier: self)
        view.backgroundColor = .white
        backgroundArtworkView.contentMode = .scaleAspectFill
        backgroundArtworkView.clipsToBounds = true
        [backgroundBlurView, backgroundArtworkView].forEach {
            $0.frame = view.bounds
            $0.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview($0, at: 0)
        }
        
        if let createdPlayerView = ViewBuilder<PlayerView>.createFromNib(withinFixedFrame: CGRect(x: 0, y: 0, width: playerPlaceholderView.bounds.size.width, height: playerPlaceholderView.bounds.size.height)) {
            playerView = createdPlayerView
            createdPlayerView.prepare(toWorkOnRootView: self)
            playerPlaceholderView.addSubview(createdPlayerView)
        }
        
        tableView.register(nibName: PlayableTableCell.typeName)
        tableView.rowHeight = PlayableTableCell.rowHeight
        tableView.backgroundColor = UIColor.clear
        
        sectionViews[PlayerQueueType.user.rawValue].onClear = { [weak self] in self?.clearUserQueue() }
        let nextHeader = sectionViews[PlayerQueueType.next.rawValue]
        nextHeader.onShuffle = { [weak self] in
            self?.player.toggleShuffle()
            self?.scrollToNextPlayingRow()
        }
        nextHeader.onRepeat = { [weak self] in
            guard let self = self else { return }
            self.player.setRepeatMode(self.player.repeatMode.nextMode)
        }
        refreshSectionHeaders()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        appDelegate.userStatistics.visited(.popupPlayer)
        reloadData()
        adjustConstraintsForCompactPlayer()
        self.playerView?.viewWillAppear(animated)
    }
    
    // Detecet device (iPad) rotation
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        nextViewSizeDueToDeviceRotation = size
        playerView?.renderAnimation(animationDuration: TimeInterval(0.0))
    }
    
    override func didRotate(from fromInterfaceOrientation: UIInterfaceOrientation) {
        nextViewSizeDueToDeviceRotation = nil
    }

    func reloadData() {
        refreshSectionHeaders()
        tableView.reloadData()
    }
    
    /// Apple Music queue headers: History, Playing Next (with Clear), Up Next from the context (with Shuffle and Repeat)
    func refreshSectionHeaders() {
        sectionViews[PlayerQueueType.prev.rawValue].display(title: "History")
        sectionViews[PlayerQueueType.user.rawValue].display(title: "Playing Next", showsClear: true)
        let contextName = player.contextName
        sectionViews[PlayerQueueType.next.rawValue].display(
            title: "Up Next",
            subtitle: contextName.isEmpty ? nil : "From \(contextName)",
            shuffle: player.isShuffle,
            repeatMode: player.repeatMode)
    }
    
    private func isSectionHidden(_ section: Int) -> Bool {
        switch PlayerQueueType(rawValue: section) {
        case .some(.prev): return player.prevQueue.isEmpty
        case .some(.user): return player.userQueue.isEmpty
        default: return false
        }
    }

    func convertCellViewToPlayerIndex(cell: PlayableTableCell) -> PlayerIndex? {
        guard let indexPath = tableView.indexPath(for: cell),
              let playerIndex = PlayerIndex.create(from: indexPath) else { return nil }
        return playerIndex
    }
    
    func changeBackground(forPlayable playable: AbstractPlayable) {
        let artwork = playable.image(setting: appDelegate.persistentStorage.settings.artworkDisplayPreference)
        let image: UIImage? = artwork == playable.defaultImage ? nil : artwork
        guard backgroundArtworkView.image != image else { return }
        UIView.transition(with: backgroundArtworkView, duration: 0.5, options: .transitionCrossDissolve, animations: {
            self.backgroundArtworkView.image = image
        })
    }
    
    func scrollToNextPlayingRow() {
        if !player.userQueue.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: 0, section: 1), at: .top, animated: true)
        } else if !player.nextQueue.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: 0, section: 2), at: .top, animated: true)
        } else if !player.prevQueue.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: player.prevQueue.count-1, section: 0), at: .top, animated: true)
        }
    }
    
    // MARK: - PopupPlayer frame height animation
    
    var frameSizeWithRotationAdjusment: CGSize {
        return nextViewSizeDueToDeviceRotation ?? view.frame.size
    }

    var availableFrameHeightForLargePlayer: CGFloat {
        guard let playerView = playerView else { return 0.0 }
        let playerOriginPoint = playerView.convert(playerView.frame.origin, to: self.view)
        return frameSizeWithRotationAdjusment.height - playerOriginPoint.y
    }
    
    func renderAnimationForCompactPlayer(ofHight: CGFloat, animationDuration: TimeInterval) {
        UIView.animate(withDuration: animationDuration, animations: ({
            self.playerPlaceholderView.frame.size.height = ofHight
            self.view.layoutIfNeeded()
        }), completion: ({ _ in
            self.adjustConstraintsForCompactPlayer()
            self.view.layoutIfNeeded()
        }))
    }
    
    func renderAnimationForLargePlayer(animationDuration: TimeInterval) {
        UIView.animate(withDuration: animationDuration, animations: ({
            self.playerPlaceholderView.frame.size.height = self.availableFrameHeightForLargePlayer
            self.adjustConstraintsForLargePlayer()
            self.view.layoutIfNeeded()
        }), completion: nil)
    }
    
    func adjustConstraintsForCompactPlayer() {
        playerViewToTableViewConstraint?.isActive = false
        playerViewToTableViewConstraint = NSLayoutConstraint(item: self.tableView!,
                               attribute: .bottom,
                               relatedBy: .equal,
                               toItem: self.view,
                               attribute: .bottom,
                               multiplier: 1.0,
                               constant: 0)
        playerViewToTableViewConstraint?.isActive = true
    }
    
    func adjustConstraintsForLargePlayer() {
        playerViewToTableViewConstraint?.isActive = false
        playerViewToTableViewConstraint = NSLayoutConstraint(item: self.tableView!,
                               attribute: .bottom,
                               relatedBy: .greaterThanOrEqual,
                               toItem: self.view,
                               attribute: .bottom,
                               multiplier: 1.0,
                               constant: 0)
        playerViewToTableViewConstraint?.isActive = true
    }

    // MARK: - Table view data source
    
    func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        return isSectionHidden(section) ? nil : sectionViews[section]
    }
    
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return isSectionHidden(section) ? CGFloat.leastNormalMagnitude : sectionViews[section].height
    }
    
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        return nil
    }
    
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        return isSectionHidden(section) ? CGFloat.leastNormalMagnitude : 8
    }

    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch(section) {
        case 0: return player.prevQueue.count
        case 1: return player.userQueue.count
        case 2: return player.nextQueue.count
        default: return 0
        }
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: PlayableTableCell = self.tableView.dequeueCell(for: tableView, at: indexPath)
        guard let playerIndex = PlayerIndex.create(from: indexPath) else { return cell }
        let playable = player.getPlayable(at: playerIndex)
        cell.backgroundColor = UIColor.clear
        // Played songs stay visible but faded, like Apple Music's history
        cell.contentView.alpha = indexPath.section == PlayerQueueType.prev.rawValue ? 0.5 : 1
        cell.display(
            playable: playable,
            playContextCb: {(_) in PlayContext()},
            rootView: self,
            playerIndexCb: convertCellViewToPlayerIndex)
        return cell
    }

    // Override to support editing the table view.
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            guard let playerIndex = PlayerIndex.create(from: indexPath) else { return }
            player.removePlayable(at: playerIndex)
            tableView.deleteRows(at: [indexPath], with: .fade)
            if isSectionHidden(indexPath.section) {
                tableView.reloadSections(IndexSet(integer: indexPath.section), with: .fade)
            }
        }
    }
    
    // Override to support rearranging the table view.
    func tableView(_ tableView: UITableView, moveRowAt fromIndexPath: IndexPath, to: IndexPath) {
        guard fromIndexPath != to,
            let fromPlayerIndex = PlayerIndex.create(from: fromIndexPath),
            let toPlayerIndex = PlayerIndex.create(from: to)
        else { return }
        player.movePlayable(from: fromPlayerIndex, to: toPlayerIndex)
        if fromIndexPath.section != to.section {
            // A section may have emptied or filled up: refresh its header once the move animation is done
            DispatchQueue.main.async { self.tableView.reloadData() }
        }
    }
    
    func clearUserQueue() {
        // The queue can empty itself while a menu offering "Clear" is open
        guard !player.userQueue.isEmpty else { return }
        tableView.beginUpdates()
        let indexPaths = (0..<player.userQueue.count).map { IndexPath(row: $0, section: 1) }
        tableView.deleteRows(at: indexPaths, with: .fade)
        appDelegate.player.clearUserQueue()
        tableView.endUpdates()
        tableView.reloadSections(IndexSet(integer: 1), with: .fade)
        playerView?.refreshPlayer()
    }

    // Override to support conditional rearranging of the table view.
    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        // Return false if you do not want the item to be re-orderable.
        return true
    }
    
    // MARK: - UIScrollViewDelegate
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        return
    }
    
    // MARK: - UITableViewDragDelegate
    func tableView(_ tableView: UITableView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
        // Create empty DragItem -> we are using tableView(_:moveRowAt:to:) method
        let itemProvider = NSItemProvider(object: String("") as NSItemProviderWriting)
        let dragItem = UIDragItem(itemProvider: itemProvider)
        return [dragItem]
    }

    // MARK: - UITableViewDropDelegate
    func tableView(_ tableView: UITableView, canHandle session: UIDropSession) -> Bool {
        return session.canLoadObjects(ofClass: NSString.self)
    }

    func tableView(_ tableView: UITableView, performDropWith coordinator: UITableViewDropCoordinator) {
        // Local drags with one item go through the existing tableView(_:moveRowAt:to:) method on the data source
        return
    }
    
    func optionsPressed() {
        appDelegate.userStatistics.usedAction(.playerOptions)
        guard let playable = self.player.currentlyPlaying else { return }
        let detailVC = LibraryEntityDetailVC()
        detailVC.display(container: playable, on: self, playContextCb: nil)
        self.present(detailVC, animated: true)
    }

}

extension PopupPlayerVC: MusicPlayable {
    func didShuffleChange() {
        refreshSectionHeaders()
    }
    
    func didRepeatChange() {
        refreshSectionHeaders()
    }
    

    func didStartPlaying() {
        self.reloadData()
    }
    
    func didPause() {
    }
    
    func didStopPlaying() {
        self.reloadData()
    }

    func didElapsedTimeChange() {
    }
    
    func didPlaylistChange() {
        self.reloadData()
    }
    
    func didArtworkChange() {
    }
    
    func closePopupPlayerAndDisplayInLibraryTab(vc: UIViewController) {
        guard let hostingTabBarVC = hostingTabBarVC else { return }
        hostingTabBarVC.closePopup(animated: true, completion: { () in
            if let hostingTabViewControllers = hostingTabBarVC.viewControllers,
               hostingTabViewControllers.count > 0,
               let libraryTabNavVC = hostingTabViewControllers[0] as? UINavigationController {
                libraryTabNavVC.pushViewController(vc, animated: false)
                hostingTabBarVC.selectedIndex = 0
            }
        })
    }

}

/// Queue section header: bold title, optional gray subtitle, and either a Clear button or Shuffle/Repeat pills
class QueueSectionHeader: UIView {
    
    var onClear: (() -> Void)?
    var onShuffle: (() -> Void)?
    var onRepeat: (() -> Void)?
    
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let clearButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .custom)
    private let repeatButton = UIButton(type: .custom)
    private static let pillSize = CGSize(width: 48, height: 30)
    
    var height: CGFloat {
        return subtitleLabel.isHidden ? 48 : 66
    }
    
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 48))
        titleLabel.font = UIFont.systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = .labelColor
        subtitleLabel.font = UIFont.systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabelColor
        clearButton.setTitle("Clear", for: .normal)
        clearButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        clearButton.tintColor = .appAccent
        clearButton.addTarget(self, action: #selector(clearPressed), for: .touchUpInside)
        shuffleButton.addTarget(self, action: #selector(shufflePressed), for: .touchUpInside)
        repeatButton.addTarget(self, action: #selector(repeatPressed), for: .touchUpInside)
        shuffleButton.accessibilityLabel = "Shuffle"
        repeatButton.accessibilityLabel = "Repeat"
        [shuffleButton, repeatButton].forEach {
            $0.layer.cornerRadius = 8
            $0.imageView?.contentMode = .scaleAspectFit
            $0.imageEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        }
        repeatButton.titleLabel?.font = UIFont(name: FontAwesomeIcon.fontName, size: 14)
        [titleLabel, subtitleLabel, clearButton, shuffleButton, repeatButton].forEach { addSubview($0) }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(title: String, subtitle: String? = nil, showsClear: Bool = false, shuffle: Bool? = nil, repeatMode: RepeatMode? = nil) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        clearButton.isHidden = !showsClear
        shuffleButton.isHidden = shuffle == nil
        repeatButton.isHidden = repeatMode == nil
        if let shuffle = shuffle {
            shuffleButton.setImage(UIImage.shuffle.withRenderingMode(.alwaysTemplate), for: .normal)
            style(pill: shuffleButton, isActive: shuffle)
            shuffleButton.accessibilityValue = shuffle ? "On" : "Off"
        }
        if let repeatMode = repeatMode {
            let suffix = repeatMode == .single ? " 1" : ""
            repeatButton.setTitle(FontAwesomeIcon.Redo.asString + suffix, for: .normal)
            style(pill: repeatButton, isActive: repeatMode != .off)
            repeatButton.accessibilityValue = repeatMode.description
        }
        setNeedsLayout()
    }
    
    private func style(pill: UIButton, isActive: Bool) {
        pill.backgroundColor = isActive ? .appAccent : UIColor(white: 0, alpha: 0.06)
        pill.tintColor = isActive ? .white : .appAccent
        pill.setTitleColor(isActive ? .white : .appAccent, for: .normal)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let margin = UIView.defaultMarginX
        let titleTop: CGFloat = 16
        let pill = Self.pillSize
        let pillY = titleTop + 12 - pill.height / 2
        repeatButton.frame = CGRect(x: bounds.width - margin - pill.width, y: pillY, width: pill.width, height: pill.height)
        shuffleButton.frame = repeatButton.frame.offsetBy(dx: -(pill.width + 8), dy: 0)
        clearButton.sizeToFit()
        clearButton.frame = CGRect(x: bounds.width - margin - clearButton.bounds.width, y: pillY, width: clearButton.bounds.width, height: pill.height)
        var trailing = bounds.width - margin
        if !shuffleButton.isHidden { trailing = shuffleButton.frame.minX - 8 }
        else if !clearButton.isHidden { trailing = clearButton.frame.minX - 8 }
        titleLabel.frame = CGRect(x: margin, y: titleTop, width: max(0, trailing - margin), height: 24)
        subtitleLabel.frame = CGRect(x: margin, y: titleTop + 26, width: max(0, bounds.width - 2 * margin), height: 18)
    }
    
    @objc private func clearPressed() { onClear?() }
    @objc private func shufflePressed() { onShuffle?() }
    @objc private func repeatPressed() { onRepeat?() }
}
