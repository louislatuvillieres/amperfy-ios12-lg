import UIKit
import AmperfyKit

/// Apple Music style album grid metrics: two columns of square rounded covers
enum AlbumGrid {
    static let margin: CGFloat = 20
    static let spacing: CGFloat = 16
    static let labelsHeight: CGFloat = 44
    
    static func itemWidth(forWidth width: CGFloat) -> CGFloat {
        return max(0, floor((width - 2 * margin - spacing) / 2))
    }
    
    static func rowHeight(forWidth width: CGFloat) -> CGFloat {
        return itemWidth(forWidth: width) + labelsHeight
    }
}

/// One album or playlist: rounded cover (a mosaic for playlists), bold title, gray subtitle
class AlbumTileView: UIControl {
    
    private let artworkImage = EntityImageView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private(set) var container: PlayableContainable?
    var album: Album? { return container as? Album }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        artistLabel.font = UIFont.systemFont(ofSize: 13)
        artistLabel.textColor = .secondaryLabelColor
        [artworkImage, titleLabel, artistLabel].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(album: Album?) {
        display(container: album, subtitle: album?.subtitle)
    }
    
    func display(container: PlayableContainable?, subtitle: String?) {
        self.container = container
        isHidden = container == nil
        guard let container = container else { return }
        artworkImage.display(container: container)
        titleLabel.text = container.name
        artistLabel.text = subtitle
        accessibilityLabel = [container.name, subtitle].compactMap { $0 }.joined(separator: ", ")
        setNeedsLayout()
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        artworkImage.frame = CGRect(x: 0, y: 0, width: width, height: width)
        // EntityImageView sets a small radius when it displays: apply ours afterwards
        artworkImage.layer.cornerRadius = 8
        artworkImage.layer.masksToBounds = true
        titleLabel.frame = CGRect(x: 0, y: width + 6, width: width, height: 19)
        artistLabel.frame = CGRect(x: 0, y: width + 25, width: width, height: 17)
    }
    
    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
}

/// "Recently Added" grid below the library list
class RecentAlbumsGridView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    private static let headerHeight: CGFloat = 56
    
    var albums = [Album]() {
        didSet {
            isHidden = albums.isEmpty
            collectionView.reloadData()
        }
    }
    var onSelect: ((Album) -> Void)?
    
    private let titleLabel = UILabel()
    private let collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.text = "Recently Added"
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .labelColor
        addSubview(titleLabel)
        
        let layout = collectionView.collectionViewLayout as! UICollectionViewFlowLayout
        layout.minimumInteritemSpacing = AlbumGrid.spacing
        layout.minimumLineSpacing = AlbumGrid.spacing
        layout.sectionInset = UIEdgeInsets(top: 0, left: AlbumGrid.margin, bottom: AlbumGrid.margin, right: AlbumGrid.margin)
        collectionView.backgroundColor = .clear
        collectionView.isScrollEnabled = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(RecentAlbumCell.self, forCellWithReuseIdentifier: RecentAlbumCell.reuseId)
        addSubview(collectionView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func height(forWidth width: CGFloat) -> CGFloat {
        guard !albums.isEmpty, width > 0 else { return 0 }
        let rows = CGFloat((albums.count + 1) / 2)
        return Self.headerHeight + rows * AlbumGrid.rowHeight(forWidth: width) + (rows - 1) * AlbumGrid.spacing + AlbumGrid.margin
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        titleLabel.frame = CGRect(x: AlbumGrid.margin, y: 20, width: bounds.width - 2 * AlbumGrid.margin, height: 28)
        collectionView.frame = CGRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight))
        collectionView.collectionViewLayout.invalidateLayout()
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return albums.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RecentAlbumCell.reuseId, for: indexPath) as! RecentAlbumCell
        cell.tile.display(album: albums[indexPath.item])
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        return CGSize(width: AlbumGrid.itemWidth(forWidth: collectionView.bounds.width), height: AlbumGrid.rowHeight(forWidth: collectionView.bounds.width))
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(albums[indexPath.item])
    }
}

class RecentAlbumCell: UICollectionViewCell {
    
    static let reuseId = "RecentAlbumCell"
    let tile = AlbumTileView(frame: .zero)
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        // The collection view handles the tap; the tile only displays
        tile.isUserInteractionEnabled = false
        contentView.addSubview(tile)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        tile.frame = contentView.bounds
    }
    
    override var isHighlighted: Bool {
        didSet { tile.isHighlighted = isHighlighted }
    }
    
    override var accessibilityLabel: String? {
        get { return tile.accessibilityLabel }
        set { }
    }
}

/// A table row showing two albums side by side, so the Albums list keeps its fetched results, search and index
class AlbumGridRowCell: UITableViewCell {
    
    static let reuseId = "AlbumGridRowCell"
    let tiles = [AlbumTileView(frame: .zero), AlbumTileView(frame: .zero)]
    var onSelect: ((PlayableContainable) -> Void)?
    /// Long press on a tile: the "…" menu
    var onMenu: ((PlayableContainable) -> Void)?
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        tiles.forEach {
            $0.addTarget(self, action: #selector(tilePressed(_:)), for: .touchUpInside)
            $0.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(tileLongPressed(_:))))
            contentView.addSubview($0)
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(left: Album, right: Album?) {
        tiles[0].display(album: left)
        tiles[1].display(album: right)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        // Cell width, as heightForRowAt uses: the 20pt margin leaves room for the A-Z index bar
        let width = AlbumGrid.itemWidth(forWidth: bounds.width)
        let height = width + AlbumGrid.labelsHeight
        tiles[0].frame = CGRect(x: AlbumGrid.margin, y: 0, width: width, height: height)
        tiles[1].frame = CGRect(x: AlbumGrid.margin + width + AlbumGrid.spacing, y: 0, width: width, height: height)
    }
    
    @objc private func tilePressed(_ tile: AlbumTileView) {
        guard let container = tile.container else { return }
        onSelect?(container)
    }
    
    @objc private func tileLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let container = (gesture.view as? AlbumTileView)?.container else { return }
        onMenu?(container)
    }
}

/// Detail header for albums, artists, genres and playlists: large centered artwork (round for artists),
/// bold title, optional pink subtitle button (the album's artist), gray info line, Arpeggi style action row
class DetailHeaderView: UIView {
    
    private static let squareArtworkSize: CGFloat = 240
    private static let roundArtworkSize: CGFloat = 200
    
    var onSubtitle: (() -> Void)?
    let actionsView = DetailActionsView()
    /// Shown instead of the title while a playlist is renamed
    let nameTextField = UITextField()
    var isEditingName = false {
        didSet {
            nameTextField.isHidden = !isEditingName
            titleLabel.isHidden = isEditingName
            if isEditingName { nameTextField.text = titleLabel.text }
        }
    }
    
    private let artworkShadow = UIView()
    private let artworkImage = EntityImageView(frame: CGRect(x: 0, y: 0, width: 240, height: 240))
    private let titleLabel = UILabel()
    private let subtitleButton = UIButton(type: .system)
    private let infoLabel = UILabel()
    private var isRoundArtwork = false
    
    private var artworkSize: CGFloat {
        return isRoundArtwork ? Self.roundArtworkSize : Self.squareArtworkSize
    }
    private var artworkCornerRadius: CGFloat {
        return isRoundArtwork ? artworkSize / 2 : 12
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        artworkShadow.layer.shadowColor = UIColor.black.cgColor
        artworkShadow.layer.shadowOpacity = 0.2
        artworkShadow.layer.shadowRadius = 12
        artworkShadow.layer.shadowOffset = CGSize(width: 0, height: 6)
        artworkShadow.addSubview(artworkImage)
        
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .labelColor
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        nameTextField.font = titleLabel.font
        nameTextField.textAlignment = .center
        nameTextField.borderStyle = .roundedRect
        nameTextField.clearButtonMode = .whileEditing
        nameTextField.isHidden = true
        nameTextField.returnKeyType = .done
        nameTextField.addTarget(nameTextField, action: #selector(UIResponder.resignFirstResponder), for: .editingDidEndOnExit)
        subtitleButton.titleLabel?.font = UIFont.systemFont(ofSize: 20)
        subtitleButton.titleLabel?.lineBreakMode = .byTruncatingTail
        subtitleButton.tintColor = .appAccent
        subtitleButton.addTarget(self, action: #selector(subtitlePressed), for: .touchUpInside)
        infoLabel.font = UIFont.systemFont(ofSize: 13)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.textAlignment = .center
        
        [artworkShadow, titleLabel, nameTextField, subtitleButton, infoLabel, actionsView].forEach { addSubview($0) }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    func display(container: PlayableContainable, subtitle: String?, info: String?, isRoundArtwork: Bool = false) {
        self.isRoundArtwork = isRoundArtwork
        artworkImage.display(container: container)
        titleLabel.text = container.name
        subtitleButton.setTitle(subtitle, for: .normal)
        subtitleButton.isHidden = subtitle == nil
        infoLabel.text = info
        infoLabel.isHidden = info?.isEmpty ?? true
        actionsView.refreshDownloadState()
        setNeedsLayout()
    }
    
    func display(album: Album) {
        var info = [String]()
        if let genre = album.genre { info.append(genre.name) }
        if album.year > 0 { info.append("\(album.year)") }
        display(container: album, subtitle: album.subtitle, info: info.joined(separator: " · "))
    }
    
    private func titleHeight(forWidth width: CGFloat) -> CGFloat {
        return ceil(titleLabel.sizeThatFits(CGSize(width: width - 2 * AlbumGrid.margin, height: .greatestFiniteMagnitude)).height)
    }
    
    func height(forWidth width: CGFloat) -> CGFloat {
        var height = 16 + artworkSize + 20 + max(titleHeight(forWidth: width), 30) + 2
        if !subtitleButton.isHidden { height += 26 }
        if !infoLabel.isHidden { height += 18 }
        return height + 20 + DetailActionsView.height + 16
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let contentWidth = width - 2 * AlbumGrid.margin
        var y: CGFloat = 16
        artworkShadow.frame = CGRect(x: (width - artworkSize) / 2, y: y, width: artworkSize, height: artworkSize)
        artworkImage.frame = artworkShadow.bounds
        // EntityImageView sets its own small radius when it displays: apply ours afterwards
        artworkImage.layer.cornerRadius = artworkCornerRadius
        artworkImage.layer.masksToBounds = true
        artworkShadow.layer.shadowPath = UIBezierPath(roundedRect: artworkShadow.bounds, cornerRadius: artworkCornerRadius).cgPath
        y += artworkSize + 20
        let titleHeight = max(self.titleHeight(forWidth: width), 30)
        titleLabel.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: titleHeight)
        nameTextField.frame = CGRect(x: AlbumGrid.margin, y: y + (titleHeight - 36) / 2, width: contentWidth, height: 36)
        y += titleHeight + 2
        if !subtitleButton.isHidden {
            subtitleButton.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: 26)
            y += 26
        }
        if !infoLabel.isHidden {
            infoLabel.frame = CGRect(x: AlbumGrid.margin, y: y, width: contentWidth, height: 18)
            y += 18
        }
        y += 20
        actionsView.frame = CGRect(x: 0, y: y, width: width, height: DetailActionsView.height)
    }
    
    @objc private func subtitlePressed() {
        onSubtitle?()
    }
}

/// Bold Apple Music style section title ("Albums", "Songs") for detail and search tables
class LargeSectionHeader: UIView {
    
    static let height: CGFloat = 44
    private let label = UILabel()
    
    init(title: String) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.height))
        backgroundColor = .backgroundColor
        label.text = title
        label.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        label.textColor = .labelColor
        addSubview(label)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(x: AlbumGrid.margin, y: 12, width: bounds.width - 2 * AlbumGrid.margin, height: 28)
    }
}

/// Horizontally scrolling row of album tiles ("Albums" on artist and genre details)
class AlbumCarouselCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    
    static let reuseId = "AlbumCarouselCell"
    static let itemWidth: CGFloat = 150
    static let rowHeight: CGFloat = itemWidth + AlbumGrid.labelsHeight + 8
    
    var albums = [Album]() {
        didSet { collectionView.reloadData() }
    }
    var onSelect: ((Album) -> Void)?
    var onMenu: ((Album) -> Void)?
    
    private let collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12
        layout.sectionInset = UIEdgeInsets(top: 0, left: AlbumGrid.margin, bottom: 0, right: AlbumGrid.margin)
        layout.itemSize = CGSize(width: AlbumCarouselCell.itemWidth, height: AlbumCarouselCell.itemWidth + AlbumGrid.labelsHeight)
        return UICollectionView(frame: .zero, collectionViewLayout: layout)
    }()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(RecentAlbumCell.self, forCellWithReuseIdentifier: RecentAlbumCell.reuseId)
        collectionView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:))))
        contentView.addSubview(collectionView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        collectionView.frame = CGRect(x: 0, y: 0, width: contentView.bounds.width, height: AlbumCarouselCell.itemWidth + AlbumGrid.labelsHeight)
    }
    
    func scroll(to album: Album) {
        guard let index = albums.firstIndex(of: album) else { return }
        collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: true)
    }
    
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return albums.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RecentAlbumCell.reuseId, for: indexPath) as! RecentAlbumCell
        cell.tile.display(album: albums[indexPath.item])
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        onSelect?(albums[indexPath.item])
    }
    
    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let indexPath = collectionView.indexPathForItem(at: gesture.location(in: collectionView)) else { return }
        onMenu?(albums[indexPath.item])
    }
}

/// Arpeggi style action row for album, playlist, artist and genre details:
/// round Shuffle button, wide pink "Play" button, round Download button (a gray check once everything is downloaded)
class DetailActionsView: UIView {
    
    static let height: CGFloat = 48
    /// Downloads bigger than this ask for confirmation first (artists and genres can hold a lot of songs)
    private static let confirmDownloadCount = 50
    
    private let shuffleButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let downloadButton = UIButton(type: .system)
    
    private var appDelegate: AppDelegate { return UIApplication.shared.delegate as! AppDelegate }
    private var containable: PlayableContainable?
    private var playContextCb: (() -> PlayContext?)?
    private weak var rootView: UIViewController?
    
    // Live download progress: a ring around the Download button, polled from Core Data while songs download
    private let ringTrackLayer = CAShapeLayer()
    private let ringProgressLayer = CAShapeLayer()
    private var trackedPlayables = [AbstractPlayable]()
    private var trackedTotal = 1
    private var cachedAtTrackingStart = 0
    private var trackingStart = Date()
    private var progressTimer: Timer?
    /// Downloads are created in the background after the tap: a song without one still counts as queued for this long
    private static let queueingGracePeriod: TimeInterval = 10
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        playButton.setTitle("Play", for: .normal)
        playButton.setImage(UIImage.play.fitted(in: 16), for: .normal)
        playButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        playButton.tintColor = .white
        playButton.backgroundColor = .appAccent
        playButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6)
        playButton.titleEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: -6)
        shuffleButton.setImage(UIImage.shuffle.fitted(in: 20), for: .normal)
        shuffleButton.accessibilityLabel = "Shuffle"
        [shuffleButton, downloadButton].forEach {
            $0.tintColor = .appAccent
            $0.backgroundColor = UIColor(white: 0, alpha: 0.06)
        }
        playButton.addTarget(self, action: #selector(playPressed), for: .touchUpInside)
        shuffleButton.addTarget(self, action: #selector(shufflePressed), for: .touchUpInside)
        downloadButton.addTarget(self, action: #selector(downloadPressed), for: .touchUpInside)
        [shuffleButton, playButton, downloadButton].forEach { addSubview($0) }
        for ring in [ringTrackLayer, ringProgressLayer] {
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 3
            ring.lineCap = .round
            downloadButton.layer.addSublayer(ring)
        }
        ringTrackLayer.strokeColor = UIColor(white: 0, alpha: 0.12).cgColor
        ringProgressLayer.strokeColor = UIColor.appAccent.cgColor
        ringProgressLayer.strokeEnd = 0
        setRingVisible(false)
        refreshDownloadState()
    }
    
    deinit {
        progressTimer?.invalidate()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
    
    /// playContextCb builds what Play and Shuffle start; containable gives the songs to download
    func prepare(containable: PlayableContainable, rootView: UIViewController, playContextCb: @escaping () -> PlayContext?) {
        self.containable = containable
        self.rootView = rootView
        self.playContextCb = playContextCb
        refreshDownloadState()
    }
    
    func refreshDownloadState() {
        let isOffline = appDelegate.persistentStorage.settings.isOfflineMode
        downloadButton.isHidden = isOffline
        guard progressTimer == nil else { return }
        let playables = containable?.playables ?? []
        let isDownloaded = !playables.isEmpty && playables.isCachedCompletely
        // Reopening a detail while its songs download: pick the ring up where it is
        let queued = playables.filter { !$0.isCached && Self.isQueued($0) }
        if !isDownloaded, !isOffline, !queued.isEmpty {
            startTracking(queued, isJustQueued: false)
            return
        }
        showIdle(isDownloaded: isDownloaded)
    }
    
    private func showIdle(isDownloaded: Bool) {
        setRingVisible(false)
        downloadButton.isEnabled = !isDownloaded && (containable?.isDownloadAvailable ?? false)
        downloadButton.setImage(isDownloaded ? Self.checkImage : UIImage.download.fitted(in: 22), for: .normal)
        downloadButton.tintColor = isDownloaded ? .secondaryLabelColor : .appAccent
        downloadButton.accessibilityLabel = "Download"
        downloadButton.accessibilityValue = isDownloaded ? "Downloaded" : nil
    }
    
    /// A download that is waiting or running (not finished, not failed)
    static func isQueued(_ playable: AbstractPlayable) -> Bool {
        guard let download = playable.playableManagedObject.download else { return false }
        return download.finishDate == nil && download.errorDate == nil
    }
    
    private func startTracking(_ playables: [AbstractPlayable], isJustQueued: Bool) {
        trackedPlayables = playables
        let allPlayables = containable?.playables ?? playables
        trackedTotal = max(playables.count, allPlayables.count)
        cachedAtTrackingStart = allPlayables.filter { $0.isCached }.count
        trackingStart = isJustQueued ? Date() : .distantPast
        downloadButton.isEnabled = true
        downloadButton.setImage(Self.stopImage, for: .normal)
        downloadButton.tintColor = .appAccent
        downloadButton.accessibilityLabel = "Cancel Download"
        downloadButton.accessibilityValue = "Downloading"
        setRingVisible(true)
        updateProgress()
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updateProgress()
        }
    }
    
    private func updateProgress() {
        let total = max(1, trackedTotal)
        let alreadyCached = cachedAtTrackingStart
        var done = 0
        var partial: Float = 0
        var isAnyPending = false
        let isInGracePeriod = Date().timeIntervalSince(trackingStart) < Self.queueingGracePeriod
        for playable in trackedPlayables {
            if playable.isCached {
                done += 1
            } else if let download = playable.playableManagedObject.download, download.errorDate == nil {
                isAnyPending = true
                partial += download.progressPercent
            } else if isInGracePeriod {
                // Not queued yet, or a failed download that is about to be reset for the retry
                isAnyPending = true
            }
        }
        let progress = (Float(alreadyCached + done) + partial) / Float(total)
        ringProgressLayer.strokeEnd = CGFloat(min(1, max(0.02, progress)))
        if done == trackedPlayables.count || !isAnyPending {
            // Everything is on the device, or the rest failed: show the check or offer a retry
            stopTracking()
            let playables = containable?.playables ?? []
            showIdle(isDownloaded: !playables.isEmpty && playables.isCachedCompletely)
        }
    }
    
    private func stopTracking() {
        progressTimer?.invalidate()
        progressTimer = nil
        trackedPlayables = []
    }
    
    private func setRingVisible(_ isVisible: Bool) {
        ringTrackLayer.isHidden = !isVisible
        ringProgressLayer.isHidden = !isVisible
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.height
        let margin = AlbumGrid.margin
        let spacing: CGFloat = 12
        shuffleButton.frame = CGRect(x: margin, y: 0, width: side, height: side)
        downloadButton.frame = CGRect(x: bounds.width - margin - side, y: 0, width: side, height: side)
        playButton.frame = CGRect(x: shuffleButton.frame.maxX + spacing, y: 0, width: max(0, downloadButton.frame.minX - spacing - shuffleButton.frame.maxX - spacing), height: side)
        shuffleButton.layer.cornerRadius = side / 2
        downloadButton.layer.cornerRadius = side / 2
        // Ring starts at 12 o'clock and runs clockwise
        let ringPath = UIBezierPath(arcCenter: CGPoint(x: side / 2, y: side / 2), radius: side / 2 - 8, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        ringTrackLayer.path = ringPath
        ringProgressLayer.path = ringPath
        playButton.layer.cornerRadius = side / 2
    }
    
    @objc private func playPressed() {
        play(isShuffled: false)
    }
    
    @objc private func shufflePressed() {
        play(isShuffled: true)
    }
    
    private func play(isShuffled: Bool) {
        guard let playContext = playContextCb?() else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        isShuffled ? appDelegate.player.playShuffled(context: playContext) : appDelegate.player.play(context: playContext)
    }
    
    @objc private func downloadPressed() {
        guard progressTimer == nil else {
            // Songs that are already on the device stay
            appDelegate.playableDownloadManager.cancelDownloads(for: trackedPlayables)
            stopTracking()
            showIdle(isDownloaded: false)
            return
        }
        guard let playables = containable?.playables.filter({ !$0.isCached }), !playables.isEmpty else { return }
        Self.confirmDownload(count: playables.count, on: rootView) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.appDelegate.playableDownloadManager.download(objects: playables)
            self.startTracking(playables, isJustQueued: true)
        }
    }
    
    /// Runs startDownload at once for small downloads, after a confirmation alert for big ones
    static func confirmDownload(count: Int, on rootView: UIViewController?, startDownload: @escaping () -> Void) {
        guard count > confirmDownloadCount, let rootView = rootView else {
            startDownload()
            return
        }
        let alert = UIAlertController(title: "Download \(count) songs?", message: "This uses network traffic and device storage.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Download", style: .default) { _ in startDownload() })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        rootView.present(alert, animated: true)
    }
    
    /// Stop square drawn in code (no SF Symbols on iOS 12)
    static let stopImage: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { _ in
            UIColor.black.setFill()
            UIBezierPath(roundedRect: CGRect(x: 5, y: 5, width: 12, height: 12), cornerRadius: 2.5).fill()
        }.withRenderingMode(.alwaysTemplate)
    }()
    
    /// Check mark drawn in code (no SF Symbols on iOS 12)
    private static let checkImage: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 20, height: 16)).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 2, y: 8.5))
            path.addLine(to: CGPoint(x: 7.5, y: 14))
            path.addLine(to: CGPoint(x: 18, y: 2))
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor.black.setStroke()
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }()
}
